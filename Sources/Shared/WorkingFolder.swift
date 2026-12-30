import Darwin
import Foundation

/// 端末を使っているプログラムから調べた，作業フォルダ．
public enum TTYFolder: Sendable, Equatable {
    case folder(String)
    /// SSH の接続先など，この Mac にはないフォルダ．
    case remote
    /// tmux など，端末の中に別の端末がある．
    case multiplexer
    case unknown

    private static let commandTimeout: TimeInterval = 1
    private static let remotePrograms: Set<String> = ["ssh", "mosh-client"]
    private static let multiplexerPrograms: Set<String> = ["tmux", "screen", "zellij"]

    /// 端末の前面で動いているプログラムの作業フォルダを調べる．AppleScript もファイルの読み取りも使わない．
    public static func lookup(ttyPath: String) -> TTYFolder {
        guard let process = foregroundProcess(ttyPath: ttyPath) else { return .unknown }
        return classify(program: name(of: process), folder: currentFolder(of: process.kp_proc.p_pid))
    }

    static func classify(program: String, folder: String?) -> TTYFolder {
        if remotePrograms.contains(program) { return .remote }
        if multiplexerPrograms.contains(program) { return .multiplexer }
        return folder.map { .folder($0) } ?? .unknown
    }

    /// 端末の前面で動いているプログラム．
    static func foregroundProgram(ttyPath: String) -> (pid: pid_t, name: String)? {
        foregroundProcess(ttyPath: ttyPath).map { ($0.kp_proc.p_pid, name(of: $0)) }
    }

    static func name(of pid: pid_t) -> String? {
        ProcessIdentity.processInfo(pid).map(name(of:))
    }

    /// プロセスを起動したときの名前．プログラムのファイル名とは異なることがある．
    public static func command(of pid: pid_t) -> String? {
        let output = ProcessRunner.run(
            executablePath: "/bin/ps", arguments: ["-o", "comm=", "-p", String(pid)], timeout: commandTimeout
        )
        guard let output, output.succeeded else { return nil }
        return String(data: output.standardOutput, encoding: .utf8)
    }

    /// 同じプロセスグループで動いているプログラムのファイル名．
    static func groupNames(of pid: pid_t) -> Set<String> {
        guard let group = ProcessIdentity.processInfo(pid)?.kp_eproc.e_pgid else { return [] }
        return Set(processes(KERN_PROC_PGRP, group).map(name(of:)))
    }

    /// 前面のプロセスグループの先頭．先に終わっていれば，同じグループのほかのプロセス．
    private static func foregroundProcess(ttyPath: String) -> kinfo_proc? {
        var status = stat()
        guard stat(ttyPath, &status) == 0, status.st_mode & S_IFMT == S_IFCHR else { return nil }
        let foreground = processes(KERN_PROC_TTY, status.st_rdev).filter { $0.kp_eproc.e_pgid == $0.kp_eproc.e_tpgid }
        return foreground.first { $0.kp_proc.p_pid == $0.kp_eproc.e_pgid } ?? foreground.first
    }

    private static func processes(_ condition: Int32, _ value: Int32) -> [kinfo_proc] {
        var name: [Int32] = [CTL_KERN, KERN_PROC, condition, value]
        var size = 0
        guard sysctl(&name, u_int(name.count), nil, &size, nil, 0) == 0, size > 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        var processes = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 1)
        size = processes.count * stride
        guard sysctl(&name, u_int(name.count), &processes, &size, nil, 0) == 0 else { return [] }
        return Array(processes.prefix(size / stride))
    }

    private static func name(of process: kinfo_proc) -> String {
        withUnsafeBytes(of: process.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// `sudo` など，ほかのユーザーのプロセスでは読めない．
    private static func currentFolder(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path.hasPrefix("/") ? path : nil
    }
}

/// タブごとの作業フォルダ．タブの端末を覚えておき，必要になったときに今のフォルダを調べる．
public struct WorkingFolders: Sendable {
    private struct Entry: Sendable {
        /// ターミナルから聞いた，タブの端末．
        var tabTTY: String?
        /// `!m` を実行した端末．tmux の中では，タブの端末とは異なる．
        var memoTTY: String?
        /// 最後に分かったフォルダ．タブを閉じた後にも使う．
        var folder: String?
    }

    private var entries: [String: Entry] = [:]

    public init() {}

    /// タブの端末を覚える．端末の名前は再利用されるため，前に使っていたタブからは外す．
    public mutating func observe(_ contextID: String, ttyPath: String?) {
        guard let ttyPath, !ttyPath.isEmpty, entries[contextID]?.tabTTY != ttyPath else { return }
        release(ttyPath, except: contextID)
        entries[contextID, default: Entry()].tabTTY = ttyPath
    }

    /// ターミナルから聞いた，タブの端末．
    public func tabTTY(of contextID: String) -> String? {
        entries[contextID]?.tabTTY
    }

    /// `!m` を実行した場所を覚える．
    public mutating func recordMemo(_ contextID: String, ttyPath: String?, folder: String?) {
        if let ttyPath {
            release(ttyPath, except: contextID)
            entries[contextID, default: Entry()].memoTTY = ttyPath
        }
        if let folder {
            entries[contextID, default: Entry()].folder = folder
        }
    }

    /// タブの今の作業フォルダ．複数のタブで共有するメモと，SSH の接続先では nil．
    public mutating func folder(
        for contextID: String, lookup: (String) -> TTYFolder = TTYFolder.lookup(ttyPath:)
    ) -> String? {
        guard !MemoArchiver.isTabIndependent(contextID) else { return nil }
        let entry = entries[contextID]
        let ownTTY = TerminalContextID.value(of: contextID, prefix: TerminalContextID.ttyPrefix)
        for ttyPath in [entry?.tabTTY ?? ownTTY, entry?.memoTTY].compactMap({ $0 }) {
            switch lookup(ttyPath) {
            case .folder(let folder):
                entries[contextID, default: Entry()].folder = folder
                return folder
            case .remote:
                entries[contextID]?.folder = nil
                return nil
            case .multiplexer, .unknown:
                continue
            }
        }
        return entry?.folder
    }

    /// 閉じたタブのフォルダ．端末の名前はほかのタブで使われていることがあるため，最後に調べた結果を使う．
    public func lastFolder(for contextID: String) -> String? {
        MemoArchiver.isTabIndependent(contextID) ? nil : entries[contextID]?.folder
    }

    private mutating func release(_ ttyPath: String, except contextID: String) {
        for id in entries.keys where id != contextID {
            if entries[id]?.tabTTY == ttyPath { entries[id]?.tabTTY = nil }
            if entries[id]?.memoTTY == ttyPath { entries[id]?.memoTTY = nil }
        }
    }
}
