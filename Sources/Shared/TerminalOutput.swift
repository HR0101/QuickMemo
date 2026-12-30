import Darwin
import Foundation

/// ターミナルに表示されている文字の読み取り元．タブを確実に特定できる場合だけ読み取る．
public enum TerminalReadRoute: Sendable, Equatable {
    case ghostty(tabID: String)
    case orca(terminalHandle: String)
    case iterm2(sessionID: String)
    case wezterm(paneID: Int)
    case terminalApp(ttyPath: String)
    case tmux(TmuxPane)

    /// 問い合わせるアプリ．tmux には，アプリを介さずに問い合わせる．
    public var bundleID: String? {
        switch self {
        case .ghostty: return TerminalBundleID.ghostty
        case .orca: return TerminalBundleID.orca
        case .iterm2: return TerminalBundleID.iTerm2
        case .wezterm: return TerminalBundleID.wezterm
        case .terminalApp: return TerminalBundleID.terminalApp
        case .tmux: return nil
        }
    }

    /// - Parameters:
    ///   - contextID: メモのタブ．
    ///   - knownBundleID: contextID から分からない場合に使う，メモを開いたターミナルの Bundle ID．
    /// - Returns: 読み取る方法がないターミナルでは nil．
    public static func route(contextID: String, terminalHandle: String?, knownBundleID: String?) -> TerminalReadRoute? {
        switch TerminalSendRouter.route(
            contextID: contextID, terminalHandle: terminalHandle, knownBundleID: knownBundleID
        ) {
        case .ghostty(let tabID): return .ghostty(tabID: tabID)
        case .orca(let handle): return .orca(terminalHandle: handle)
        case .iterm2(let sessionID): return .iterm2(sessionID: sessionID)
        case .wezterm(let paneID): return .wezterm(paneID: paneID)
        case .tmux(let pane): return .tmux(pane)
        case .clipboard:
            guard knownBundleID == TerminalBundleID.terminalApp else { return nil }
            return TerminalContextID.value(of: contextID, prefix: TerminalContextID.ttyPrefix)
                .map { .terminalApp(ttyPath: $0) }
        }
    }
}

/// ターミナルから読み取った文字．
public struct TerminalOutput: Sendable, Equatable {
    /// 選択範囲がないときに取り込む行数．
    public static let lineLimit = 50
    private static let minimumFenceLength = 3

    public var text: String
    /// 選択範囲なら，行数を減らさずにすべて取り込む．
    public var isSelection: Bool

    public init(text: String, isSelection: Bool) {
        self.text = text
        self.isSelection = isSelection
    }

    /// Markdown のコードブロックにする．文字がなければ nil．
    public var codeBlock: String? {
        // 見えない文字や制御文字は，メモから送り直したときに命令として働くことがあるため取り除く．
        var lines = OutgoingText(text).text.split(separator: "\n", omittingEmptySubsequences: false).map(Self.trimmingEnd)
        while lines.last?.isEmpty == true { lines.removeLast() }
        if !isSelection {
            lines = Array(lines.suffix(Self.lineLimit))
        }
        lines = Array(lines.drop(while: \.isEmpty))
        guard !lines.isEmpty else { return nil }
        // 中にコードブロックがあっても，途中で終わらないようにする．
        let longestRun = lines.map(Self.longestBacktickRun).max() ?? 0
        let fence = String(repeating: "`", count: max(Self.minimumFenceLength, longestRun + 1))
        return ([fence] + lines + [fence]).joined(separator: "\n")
    }

    /// 画面の幅まで埋めた空白を除く．
    private static func trimmingEnd(_ line: Substring) -> String {
        guard let end = line.lastIndex(where: { !$0.isWhitespace }) else { return "" }
        return String(line[...end])
    }

    private static func longestBacktickRun(in line: String) -> Int {
        line.split(whereSeparator: { $0 != "`" }).map(\.count).max() ?? 0
    }
}

/// Ghostty が，画面や選択範囲を書き出した一時ファイル．
/// Ghostty には文字を直接渡す方法がなく，一時フォルダに書き出して，その場所をクリップボードにコピーする．
/// クリップボードには利用者がコピーした別のファイルの場所が入ることもあるため，そこに書かれた場所は使わず，
/// 書き出しの前にはなかったファイルを探す．
public struct GhosttyExport: Sendable {
    public enum Content: String, Sendable {
        case selection
        case screen

        /// Ghostty の操作の名前．
        public var action: String { "write_\(rawValue)_file:copy,plain" }

        var fileName: String { "\(rawValue).txt" }
    }

    /// Ghostty が作るフォルダの名前．16 バイトの乱数を Base64 で表したもの．
    private static let folderNameLength = 22
    private static let folderNameCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
    /// 画面を書き出したファイルには過去の出力も含まれるため，末尾だけを読む（バイト）．
    private static let maxBytes: off_t = 1_048_576

    private let directory: URL
    private let existingNames: Set<String>

    /// 書き出しを頼む前に作る．
    public init(directory: URL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)) {
        self.directory = directory
        existingNames = Self.folderNames(in: directory)
    }

    /// 書き出されたファイルを読み，消す．書き出されていないときと，どれか特定できないときは，何も消さずに nil を返す．
    public func take(_ content: Content) -> String? {
        let candidates = Self.folderNames(in: directory).subtracting(existingNames)
            .map { directory.appendingPathComponent($0, isDirectory: true) }
            .filter { Self.isExport($0, of: content) }
        guard candidates.count == 1, let folder = candidates.first else { return nil }
        let file = folder.appendingPathComponent(content.fileName)
        guard let text = Self.read(file) else { return nil }
        unlink(file.path)
        rmdir(folder.path)
        return text
    }

    /// クリップボードの文字が，Ghostty が書き出したファイルの場所か．
    public static func isExportPath(_ text: String) -> Bool {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        guard text.hasPrefix("/"), let file = parts.last, let folder = parts.dropLast().last else { return false }
        return [Content.selection, .screen].contains { $0.fileName == file } && isFolderName(String(folder))
    }

    private static func isFolderName(_ name: String) -> Bool {
        name.count == folderNameLength && name.allSatisfy(folderNameCharacters.contains)
    }

    private static func folderNames(in directory: URL) -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return Set(names.filter(isFolderName))
    }

    /// 自分のフォルダで，中には目的のファイルだけがあるか．
    private static func isExport(_ folder: URL, of content: Content) -> Bool {
        var status = stat()
        guard lstat(folder.path, &status) == 0, status.st_mode & S_IFMT == S_IFDIR, status.st_uid == getuid() else {
            return false
        }
        return (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) == [content.fileName]
    }

    private static func read(_ file: URL) -> String? {
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var status = stat()
        guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG, status.st_uid == getuid() else {
            return nil
        }
        let isTruncated = status.st_size > maxBytes
        do {
            if isTruncated {
                try handle.seek(toOffset: UInt64(status.st_size - maxBytes))
            }
            let text = String(decoding: try handle.readToEnd() ?? Data(), as: UTF8.self)
            // 途中から読んだときの最初の行は，文字の途中で切れていることがある．
            return isTruncated ? String(text.drop { !$0.isNewline }.dropFirst()) : text
        } catch {
            return nil
        }
    }
}

extension TerminalScripts {
    /// 指定したタブの選択範囲か画面を，一時ファイルに書き出す．タブが見つからなければ false を返す．
    public static func ghosttyExport(_ content: GhosttyExport.Content, tabID: String) -> String {
        """
        with timeout of \(timeoutSeconds) seconds
            tell application "Ghostty"
                set wantedTabID to \(EditorTextHelpers.appleScriptStringLiteral(tabID))
                repeat with w in windows
                    repeat with t in tabs of w
                        if (id of t) is wantedTabID then
                            return perform action "\(content.action)" on focused terminal of t
                        end if
                    end repeat
                end repeat
                return false
            end tell
        end timeout
        """
    }

    /// 指定した端末を使っているタブの，過去の出力を含む文字を返す．見つからなければ何も返さない．
    public static func terminalAppText(ttyPath: String) -> String {
        """
        with timeout of \(timeoutSeconds) seconds
            tell application "Terminal"
                set wantedTTY to \(EditorTextHelpers.appleScriptStringLiteral(ttyPath))
                repeat with w in windows
                    repeat with t in tabs of w
                        if (tty of t) is wantedTTY then return history of t
                    end repeat
                end repeat
            end tell
        end timeout
        """
    }

    /// 指定したセッションの画面に見えている文字を返す．見つからなければ何も返さない．
    public static func iTerm2Text(sessionID: String) -> String {
        """
        with timeout of \(timeoutSeconds) seconds
            tell application "iTerm2"
                set wantedID to \(EditorTextHelpers.appleScriptStringLiteral(sessionID))
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in sessions of t
                            if (unique ID of s) is wantedID then
                                return contents of s
                            end if
                        end repeat
                    end repeat
                end repeat
            end tell
        end timeout
        """
    }
}

extension OrcaCLI {
    /// 画面に見えている文字を読む．累積の出力は，描き直した行が重なって読めないため使わない．
    public static func readArguments(handle: String) -> [String] {
        ["terminal", "read", "--terminal=\(handle)", "--screen", "--json"]
    }

    public static func screenText(fromReadJSON data: Data) -> String? {
        struct Response: Decodable {
            struct Terminal: Decodable {
                var tail: [String]
                /// 読み取った方法．この項目を返さない古い Orca もある．
                var source: String?
            }
            struct Result: Decodable {
                var terminal: Terminal
            }
            var result: Result
        }
        guard let terminal = try? JSONDecoder().decode(Response.self, from: data).result.terminal,
              terminal.source == nil || terminal.source == "screen"
        else { return nil }
        return terminal.tail.joined(separator: "\n")
    }
}

extension WezTermCLI {
    /// 画面と，それより前の数十行を読む．
    public static func readArguments(paneID: Int) -> [String] {
        ["cli", "get-text", "--pane-id", String(paneID), "--start-line", String(-TerminalOutput.lineLimit)]
    }
}
