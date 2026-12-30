import Darwin
import Foundation
import Security

/// QuickMemo の状態を調べる．直したり，アプリを起動したり，許可を求めたりはしない．
struct Doctor {
    private static let quarantineAttribute = "com.apple.quarantine"
    private static let connectionTimeoutMs = 2500
    private static let copyTimeout: TimeInterval = 3
    /// Apple が発行した Developer ID の証明書だけが満たす条件．
    private static let developerIDRequirement =
        "anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"

    let executable: URL?
    let app: URL?
    let terminal: TerminalContextHint

    func run(copies: Bool) -> Int32 {
        let report = DiagnosticReport(facts())
        print(report.text(isAnonymous: false))
        if copies {
            guard copy(report.text(isAnonymous: true)) else {
                fputs(L10n.tr(ja: "コピーできませんでした\n", en: "Could not copy the report\n"), stderr)
                return 1
            }
            let message = L10n.tr(
                ja: "\n場所とタブの ID を除いた結果をコピーしました．", en: "\nCopied the report without paths and tab IDs."
            )
            print(message)
        }
        return report.hasProblem ? 1 : 0
    }

    private func copy(_ text: String) -> Bool {
        ProcessRunner.run(
            executablePath: "/usr/bin/pbcopy", arguments: [], extraEnvironment: ["LC_ALL": "en_US.UTF-8"],
            standardInput: text, timeout: Self.copyTimeout
        )?.succeeded == true
    }

    private func facts() -> DiagnosticFacts {
        var facts = DiagnosticFacts()
        let version = ProcessInfo.processInfo.operatingSystemVersion
        facts.systemVersion = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        facts.installation = installation
        facts.otherCommands = otherCommands
        facts.app = app.map(appFacts)
        facts.connection = connection
        facts.privateItems = privateItems
        facts.terminal = terminal
        facts.isInsideTmux = ProcessInfo.processInfo.environment["TMUX"]?.isEmpty == false
        return facts
    }

    private var installation: DiagnosticFacts.Installation {
        guard let executable else { return .archive }
        if executable.path.contains("/Caskroom/") { return .homebrew }
        let root = executable.deletingLastPathComponent().deletingLastPathComponent()
        let source = root.appendingPathComponent("Sources/Shared/IPCProtocol.swift")
        return FileManager.default.fileExists(atPath: source.path) ? .source : .archive
    }

    /// 同じファイルを指すリンクは除く．
    private var otherCommands: [String] {
        guard let executable else { return [] }
        let folders = ProcessInfo.processInfo.environment["PATH"]?.split(separator: ":").map(String.init) ?? []
        var found: [String] = []
        for folder in folders {
            let path = URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("quick-memo").path
            guard FileManager.default.isExecutableFile(atPath: path), !found.contains(path),
                  URL(fileURLWithPath: path).resolvingSymlinksInPath().path != executable.path
            else { continue }
            found.append(path)
        }
        return found
    }

    private func appFacts(_ url: URL) -> DiagnosticFacts.App {
        let information = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
        return DiagnosticFacts.App(
            path: url.path,
            version: information?["CFBundleShortVersionString"] as? String,
            signature: signature(of: url),
            isQuarantined: getxattr(url.path, Self.quarantineAttribute, nil, 0, 0, 0) >= 0
        )
    }

    private func signature(of url: URL) -> DiagnosticFacts.Signature {
        var code: SecStaticCode?
        let checks = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, checks, nil) == errSecSuccess
        else { return .invalid }

        var requirement: SecRequirement?
        SecRequirementCreateWithString(Self.developerIDRequirement as CFString, [], &requirement)
        if let requirement, SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess {
            return .developerID
        }
        var information: CFDictionary?
        SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information)
        let flags = (information as? [String: Any])?[kSecCodeInfoFlags as String] as? UInt32 ?? 0
        return SecCodeSignatureFlags(rawValue: flags).contains(.adhoc) ? .adHoc : .other
    }

    private var connection: DiagnosticFacts.Connection {
        do {
            let response = try IPCClient().send(
                IPCRequest(command: .ping, isQuery: true), timeoutMs: Self.connectionTimeoutMs
            )
            return response.diagnostics.map { .connected($0) } ?? .outdated
        } catch IPCSocketError.connectFailed(ENOENT), IPCSocketError.connectFailed(ECONNREFUSED) {
            return .notRunning
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// 存在するものだけを調べる．保存がオフなら，メモのファイルはない．
    private var privateItems: [DiagnosticFacts.PrivateItem] {
        let data = QuickMemoPaths.dataDirectory()
        let paths = [
            (L10n.tr(ja: "通信用のフォルダ", en: "Socket folder"), QuickMemoPaths.socketDirectory()),
            (L10n.tr(ja: "通信用のソケット", en: "Socket"), QuickMemoPaths.socketPath()),
            (L10n.tr(ja: "保存先のフォルダ", en: "Data folder"), data.path),
            (L10n.tr(ja: "保存したメモ", en: "Saved memos"), MemoArchiveFile().url.path),
            (L10n.tr(ja: "送信の履歴", en: "Send history"), data.appendingPathComponent("history.jsonl").path),
        ]
        return paths.compactMap { name, path in
            var info = stat()
            guard lstat(path, &info) == 0 else { return nil }
            let permissions = S_IRWXU | S_IRWXG | S_IRWXO
            return DiagnosticFacts.PrivateItem(
                name: name, path: path, mode: info.st_mode & permissions, isOwnedByUser: info.st_uid == getuid(),
                isDirectory: info.st_mode & S_IFMT == S_IFDIR
            )
        }
    }
}
