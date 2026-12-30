import Foundation

/// ターミナルへ送る文章．画面では見えない文字を取り除き，見たとおりの内容だけを届ける．
public struct OutgoingText: Sendable, Equatable {
    public let text: String
    /// 取り除いた文字の数．
    public let removedCount: Int

    /// AppKit の編集画面で，改行として表示される文字．
    private static let lineBreaks: Set<UInt32> = [0x0A, 0x0D, 0x85, 0x2028, 0x2029]
    /// 絵文字や一部の言語では，文字をつなぐ・分けるために必要な文字．
    private static let joiners: ClosedRange<UInt32> = 0x200C...0x200D
    /// 旗の絵文字の一部として使われる文字．それ以外では，見えない文章を埋め込むために使われる．
    private static let tags: ClosedRange<UInt32> = 0xE0000...0xE007F
    private static let flagBase: UInt32 = 0x1F3F4
    /// 直前の文字の形を選ぶ文字．続けて並べると，見えない文章を埋め込める．
    private static let variationSelectors: ClosedRange<UInt32> = 0xFE00...0xFE0F
    /// 「葛󠄀」のような，漢字の異体字を選ぶ文字．
    private static let ideographicSelectors: ClosedRange<UInt32> = 0xE0100...0xE01EF

    public init(_ raw: String) {
        let scalars = Array(raw.unicodeScalars)
        var kept = String.UnicodeScalarView()
        var removed = 0
        var isInFlag = false

        for (index, scalar) in scalars.enumerated() {
            let value = scalar.value
            if value != Self.flagBase && !Self.tags.contains(value) {
                isInFlag = false
            }
            if Self.lineBreaks.contains(value) {
                // CRLF は 1 つの改行として扱う．
                let isSecondOfCRLF = value == 0x0A && index > 0 && scalars[index - 1].value == 0x0D
                if !isSecondOfCRLF {
                    kept.append("\n")
                }
                continue
            }
            let isKept: Bool
            if value == Self.flagBase {
                isInFlag = true
                isKept = true
            } else if Self.tags.contains(value) {
                isKept = isInFlag
            } else if Self.joiners.contains(value) {
                isKept = Self.joins(scalars, at: index)
            } else if Self.variationSelectors.contains(value) || Self.ideographicSelectors.contains(value) {
                isKept = Self.selectsVariation(scalars, at: index)
            } else {
                isKept = !Self.isInvisible(value)
            }
            if isKept {
                kept.append(scalar)
            } else {
                removed += 1
            }
        }
        text = String(kept)
        removedCount = removed
    }

    private static func isInvisible(_ value: UInt32) -> Bool {
        switch value {
        case 0x09:
            return false
        // 制御文字．ESC などは，端末への命令として働く．
        case 0x00...0x1F, 0x7F...0x9F:
            return true
        // 文字の並びを逆にして，実際と違う文章に見せられる．
        case 0x202A...0x202E, 0x2066...0x2069:
            return true
        // 幅のない空白など．
        case 0xAD, 0x200B, 0x2060, 0xFEFF:
            return true
        // 文字の向きの目印と，数式の見えない記号など．
        case 0x061C, 0x200E, 0x200F, 0x2061...0x2064, 0x206A...0x206F:
            return true
        default:
            return false
        }
    }

    /// 前後が ASCII 以外の文字のときだけ，つなぐ役割があるとみなす．つなぐ文字だけが続くことはない．
    private static func joins(_ scalars: [Unicode.Scalar], at index: Int) -> Bool {
        guard index > 0, index + 1 < scalars.count else { return false }
        return [scalars[index - 1], scalars[index + 1]].allSatisfy { !$0.isASCII && !joiners.contains($0.value) }
    }

    /// 形を選べる文字の直後の 1 つだけを残す．
    private static func selectsVariation(_ scalars: [Unicode.Scalar], at index: Int) -> Bool {
        guard index > 0 else { return false }
        let base = scalars[index - 1].properties
        return base.isIdeographic || (variationSelectors.contains(scalars[index].value) && (base.isEmoji || base.isMath))
    }
}

/// 実行すると元に戻しにくい操作を見つける．確認を出すための目安で，すべてを見つけるものではない．
public enum RiskyCommand {
    // 日本語の文章に続けて書かれたコマンドも見つけるため，単語の区切りは ASCII だけで判断する．
    private static let wordStart = "(?<![A-Za-z0-9_-])"
    private static let wordEnd = "(?![A-Za-z0-9_-])"
    private static let git = #"git\s+(?:-\S+\s+(?:[^-\s]\S*\s+)?)*"#
    /// 同じコマンドの中で，目的のオプションまでに現れる引数．長い文章でも時間がかからないよう，長さを限る．
    private static let arguments = #"\s(?:[^\n;&|]{0,200}\s)?"#

    /// ダウンロードした内容などを，そのままシェルで実行する．
    private static let pipeToShell = #"\|\s*(?:sudo\s+)?(?:/[A-Za-z0-9_./-]*/)?(?:ba|z|da|k|fi)?sh"# + wordEnd
    private static let commands = [
        // rm -r，rm -rf，rm -f --recursive など．
        #"rm\s+(?:-[A-Za-z-]+\s+)*(?:-[A-Za-z]*[rR][A-Za-z]*|--recursive)"# + wordEnd,
        #"sudo\s+[-A-Za-z0-9_./~$]+"#,
        // --force-with-lease は，他の人の変更を上書きしない．
        git + "push" + arguments + "(?:-[A-Za-z]*f[A-Za-z]*|--force)" + wordEnd,
        git + "reset" + arguments + "--hard" + wordEnd,
        git + "clean" + arguments + "(?:-[A-Za-z]*f[A-Za-z]*|--force)" + wordEnd,
        "dd" + arguments + #"of=/dev/\S+"#,
        #"mkfs(?:\.[a-z0-9]+)?\s+[-/]\S+"#,
        #"diskutil\s+(?:erase|partition|secureErase|zero)[A-Za-z]*"#,
        #"(?i:drop\s+(?:table|database|schema)\s+[A-Za-z0-9_`"]+)"#,
        // 小文字の -d は，取り込んでいない変更があれば止まる．
        git + "branch" + arguments + "(?:-[A-Za-z]*D[A-Za-z]*)" + wordEnd,
        #"(?:terraform|tofu)\s+(?:-\S+\s+)*(?:destroy|apply"# + arguments + "--?destroy)" + wordEnd,
        #"(?:kubectl|oc)\s+(?:-\S+\s+(?:[^-\s]\S*\s+)?)*delete\s+[-A-Za-z]\S*"#,
        #"gh\s+(?:repo|release)\s+delete"# + wordEnd,
        #"docker\s+(?:system|volume)\s+prune"# + wordEnd,
        #"find\s"# + #"[^\n;&|]{0,200}\s-delete"# + wordEnd,
        #"aws\s+(?:-\S+\s+(?:[^-\s]\S*\s+)?)*s3\s+(?:rm"# + arguments + "--recursive|rb" + arguments + "--force)" + wordEnd,
    ]
    private static let patterns = (commands.map { wordStart + $0 } + [pipeToShell])
        .compactMap { try? NSRegularExpression(pattern: $0) }

    private static let remoteCommands: Set<Substring> = ["ssh", "mosh"]
    private static let productionNames: Set<Substring> = ["prod", "production"]

    /// 最初に見つかったコマンドを，その行の終わりまで返す．
    public static func find(in text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        let location = patterns.compactMap { $0.firstMatch(in: text, range: range)?.range.location }.min()
        guard let location, let start = Range(NSRange(location: location, length: 0), in: text)?.lowerBound else {
            return nil
        }
        return text[start...].prefix { !$0.isNewline }.trimmingCharacters(in: .whitespaces)
    }

    /// 管理者や本番環境，別のコンピュータにつながっていそうなタブか．
    /// AI CLI はタブ名に作業の内容を付けるため，「ssh 設定の修正」のような文章は対象にしない．
    public static func isSensitiveTab(label: String) -> Bool {
        // 作業中を表す記号などを除く．
        let words = label.split(whereSeparator: \.isWhitespace).filter { $0.contains { $0.isLetter || $0.isNumber } }
        if words.contains(where: { $0.hasPrefix("root@") || isProductionHost($0, isWholeLabel: words.count == 1) }) {
            return true
        }
        guard let command = words.first, remoteCommands.contains(command), words.count > 1 else { return false }
        // 「ssh -p 22 host」のように，オプションと接続先だけでできているか．
        let arguments = words.dropFirst()
        let hosts = arguments.filter { !$0.hasPrefix("-") && Int($0) == nil }
        return hosts.count == 1 && arguments.allSatisfy { $0.allSatisfy(\.isASCII) }
    }

    private static func isProductionHost(_ word: Substring, isWholeLabel: Bool) -> Bool {
        // 「user@host:フォルダ」のホスト名までを見る．フォルダのパスは対象にしない．
        let host = word.prefix { $0 != ":" }
        guard !host.contains("/") else { return false }
        let parts = host.lowercased().split { "@.-_".contains($0) }
        guard parts.count > 1 || isWholeLabel else { return false }
        return parts.contains { part in
            productionNames.contains(part.prefix(while: \.isLetter)) && part.drop(while: \.isLetter).allSatisfy(\.isNumber)
        }
    }
}
