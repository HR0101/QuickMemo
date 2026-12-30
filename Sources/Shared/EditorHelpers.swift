import Foundation

/// 標準入力から受け取った文章．UTF-8 でないログも，黙って捨てずに読む．
public struct PipedText: Sendable, Equatable {
    public enum Reading: Sendable, Equatable {
        case unicode
        /// UTF-8 ではないため，日本語の文字コードと推測して読んだ．
        case guessedJapanese
        /// 読めない文字を「�」に置き換えた．
        case replacedCharacters
    }

    public let text: String
    public let reading: Reading

    private static let replacement: Unicode.Scalar = "\u{FFFD}"
    private static let byteOrderMark = "\u{FEFF}"
    /// 日本語の環境で，UTF-8 の次によく使われる文字コード．
    private static let otherEncodings: [String.Encoding] = [.shiftJIS, .japaneseEUC]

    public init(_ data: Data) {
        if let text = Self.decodedUnicode(data) {
            self.init(text: text, reading: .unicode)
            return
        }
        let lossy = String(decoding: data, as: UTF8.self)
        // 一部だけが壊れた UTF-8 か，別の文字コードかを，読めた文字の数で見分ける．
        let broken = lossy.unicodeScalars.lazy.filter { $0 == Self.replacement }.count
        let readable = lossy.unicodeScalars.lazy.filter { !$0.isASCII && $0 != Self.replacement }.count
        if broken > readable, let text = Self.decodedJapanese(data) {
            self.init(text: text, reading: .guessedJapanese)
        } else {
            self.init(text: lossy, reading: .replacedCharacters)
        }
    }

    private init(text: String, reading: Reading) {
        self.text = text.hasPrefix(Self.byteOrderMark) ? String(text.dropFirst()) : text
        self.reading = reading
    }

    /// 元の文章と違うかもしれないときの説明．
    public var notice: String? {
        switch reading {
        case .unicode:
            return nil
        case .guessedJapanese:
            return L10n.tr(
                ja: "UTF-8 ではないため，日本語の文字コードとして読みました",
                en: "The input is not UTF-8, so it was read as Japanese text"
            )
        case .replacedCharacters:
            return L10n.tr(ja: "読めない文字を「�」に置き換えました", en: "Unreadable characters were replaced with “�”")
        }
    }

    private static func decodedUnicode(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        return String(data: data, encoding: .utf8)
    }

    private static func decodedJapanese(_ data: Data) -> String? {
        var text: NSString?
        var isLossy: ObjCBool = false
        let encoding = NSString.stringEncoding(
            for: data,
            encodingOptions: [
                .suggestedEncodingsKey: otherEncodings.map(\.rawValue), .useOnlySuggestedEncodingsKey: true,
                .allowLossyKey: false,
            ],
            convertedString: &text,
            usedLossyConversion: &isLossy
        )
        return encoding == 0 || isLossy.boolValue ? nil : text as String?
    }
}

public enum EditorTextHelpers {
    public static func toggleChecklist(in text: String, selectedRange: NSRange) -> (newText: String, newRange: NSRange) {
        let ns = text as NSString
        let safeLoc = min(max(0, selectedRange.location), ns.length)
        let safeLen = min(max(0, selectedRange.length), ns.length - safeLoc)
        let safeRange = NSRange(location: safeLoc, length: safeLen)

        let lineRange = ns.lineRange(for: safeRange)
        let block = ns.substring(with: lineRange)
        let hasTrailingNewline = block.hasSuffix("\n")
        let core = hasTrailingNewline ? String(block.dropLast()) : block
        let lines = core.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        var toggledLines: [String] = []
        var deltaFirstLine = 0
        var totalDelta = 0

        for (idx, line) in lines.enumerated() {
            if lines.count > 1 && line.trimmingCharacters(in: .whitespaces).isEmpty {
                toggledLines.append(line)
                continue
            }
            let updated = toggleSingleLineChecklist(line)
            let diff = (updated as NSString).length - (line as NSString).length
            if idx == 0 {
                deltaFirstLine = diff
            }
            totalDelta += diff
            toggledLines.append(updated)
        }

        let replacement = toggledLines.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")
        let newText = ns.replacingCharacters(in: lineRange, with: replacement)

        let newLoc: Int
        let newLen: Int
        if safeLen == 0 {
            newLoc = max(lineRange.location, min((newText as NSString).length, safeLoc + deltaFirstLine))
            newLen = 0
        } else {
            newLoc = lineRange.location
            newLen = max(0, (replacement as NSString).length - (hasTrailingNewline ? 1 : 0))
        }
        return (newText, NSRange(location: newLoc, length: newLen))
    }

    private static func toggleSingleLineChecklist(_ line: String) -> String {
        let indent = String(line.prefix { $0 == " " || $0 == "\t" })
        let rest = String(line.dropFirst(indent.count))

        if rest.hasPrefix("- [ ] ") || rest.hasPrefix("* [ ] ") {
            let marker = rest.prefix(1)
            return indent + "\(marker) [x] " + rest.dropFirst(6)
        }
        if rest == "- [ ]" || rest == "* [ ]" {
            let marker = rest.prefix(1)
            return indent + "\(marker) [x]"
        }
        if rest.hasPrefix("- [x] ") || rest.hasPrefix("- [X] ") || rest.hasPrefix("* [x] ") || rest.hasPrefix("* [X] ") {
            let marker = rest.prefix(1)
            return indent + "\(marker) [ ] " + rest.dropFirst(6)
        }
        if rest == "- [x]" || rest == "- [X]" || rest == "* [x]" || rest == "* [X]" {
            let marker = rest.prefix(1)
            return indent + "\(marker) [ ]"
        }
        if rest.hasPrefix("- ") || rest.hasPrefix("* ") {
            let marker = rest.prefix(1)
            return indent + "\(marker) [ ] " + rest.dropFirst(2)
        }
        return indent + "- [ ] " + rest
    }

    public static func handleReturnAutoList(in text: String, selectedRange: NSRange) -> (newText: String, newRange: NSRange)? {
        guard selectedRange.length == 0 else { return nil }
        let ns = text as NSString
        guard selectedRange.location <= ns.length else { return nil }

        let lineRange = ns.lineRange(for: selectedRange)
        let rawLine = ns.substring(with: lineRange)
        let lineBody = rawLine.hasSuffix("\n") ? String(rawLine.dropLast()) : rawLine
        let bodyNS = lineBody as NSString
        let offsetInLine = selectedRange.location - lineRange.location

        if let match = firstMatch(#"^([ \t]*)([-*]\s+\[[ xX]\]\s+)(.*)$"#, in: lineBody) {
            let indent = bodyNS.substring(with: match.range(at: 1))
            let prefix = bodyNS.substring(with: match.range(at: 2))
            let content = bodyNS.substring(with: match.range(at: 3))
            let prefixLen = (indent as NSString).length + (prefix as NSString).length
            guard offsetInLine >= prefixLen else { return nil }

            if content.trimmingCharacters(in: .whitespaces).isEmpty {
                let clearRange = NSRange(location: lineRange.location, length: bodyNS.length)
                let updated = ns.replacingCharacters(in: clearRange, with: "")
                return (updated, NSRange(location: lineRange.location, length: 0))
            }
            let bulletChar = prefix.first ?? "-"
            let insertion = "\n" + indent + "\(bulletChar) [ ] "
            let updated = ns.replacingCharacters(in: selectedRange, with: insertion)
            return (updated, NSRange(location: selectedRange.location + (insertion as NSString).length, length: 0))
        }

        if let match = firstMatch(#"^([ \t]*)([-*]\s+)(.*)$"#, in: lineBody) {
            let indent = bodyNS.substring(with: match.range(at: 1))
            let prefix = bodyNS.substring(with: match.range(at: 2))
            let content = bodyNS.substring(with: match.range(at: 3))
            let prefixLen = (indent as NSString).length + (prefix as NSString).length
            guard offsetInLine >= prefixLen else { return nil }

            if content.trimmingCharacters(in: .whitespaces).isEmpty {
                let clearRange = NSRange(location: lineRange.location, length: bodyNS.length)
                let updated = ns.replacingCharacters(in: clearRange, with: "")
                return (updated, NSRange(location: lineRange.location, length: 0))
            }
            let insertion = "\n" + indent + prefix
            let updated = ns.replacingCharacters(in: selectedRange, with: insertion)
            return (updated, NSRange(location: selectedRange.location + (insertion as NSString).length, length: 0))
        }

        if let match = firstMatch(#"^([ \t]*)(\d+)\.\s+(.*)$"#, in: lineBody) {
            let indent = bodyNS.substring(with: match.range(at: 1))
            let numStr = bodyNS.substring(with: match.range(at: 2))
            let content = bodyNS.substring(with: match.range(at: 3))
            let prefixLen = (indent as NSString).length + (numStr as NSString).length + 2
            guard offsetInLine >= prefixLen, let num = Int(numStr) else { return nil }

            if content.trimmingCharacters(in: .whitespaces).isEmpty {
                let clearRange = NSRange(location: lineRange.location, length: bodyNS.length)
                let updated = ns.replacingCharacters(in: clearRange, with: "")
                return (updated, NSRange(location: lineRange.location, length: 0))
            }
            let insertion = "\n" + indent + "\(num + 1). "
            let updated = ns.replacingCharacters(in: selectedRange, with: insertion)
            return (updated, NSRange(location: selectedRange.location + (insertion as NSString).length, length: 0))
        }

        return nil
    }

    public static func indentLines(in text: String, selectedRange: NSRange, indent: Bool) -> (newText: String, newRange: NSRange) {
        let ns = text as NSString
        let safeLoc = min(max(0, selectedRange.location), ns.length)
        let safeLen = min(max(0, selectedRange.length), ns.length - safeLoc)
        let safeRange = NSRange(location: safeLoc, length: safeLen)

        if indent && safeLen == 0 {
            let updated = ns.replacingCharacters(in: safeRange, with: "  ")
            return (updated, NSRange(location: safeLoc + 2, length: 0))
        }

        let lineRange = ns.lineRange(for: safeRange)
        let block = ns.substring(with: lineRange)
        let hasTrailingNewline = block.hasSuffix("\n")
        let core = hasTrailingNewline ? String(block.dropLast()) : block
        let lines = core.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        var newLines: [String] = []
        var firstLineDelta = 0
        for (idx, line) in lines.enumerated() {
            let updatedLine: String
            if indent {
                if lines.count > 1 && line.isEmpty {
                    updatedLine = line
                } else {
                    updatedLine = "  " + line
                }
            } else {
                if line.hasPrefix("  ") {
                    updatedLine = String(line.dropFirst(2))
                } else if line.hasPrefix(" ") || line.hasPrefix("\t") {
                    updatedLine = String(line.dropFirst(1))
                } else {
                    updatedLine = line
                }
            }
            if idx == 0 {
                firstLineDelta = (updatedLine as NSString).length - (line as NSString).length
            }
            newLines.append(updatedLine)
        }

        let replacement = newLines.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")
        let newText = ns.replacingCharacters(in: lineRange, with: replacement)
        if safeLen == 0 {
            let targetLoc = max(lineRange.location, safeLoc + firstLineDelta)
            return (newText, NSRange(location: targetLoc, length: 0))
        } else {
            let newLen = max(0, (replacement as NSString).length - (hasTrailingNewline ? 1 : 0))
            return (newText, NSRange(location: lineRange.location, length: newLen))
        }
    }

    /// 指定した位置にあるチェックボックスを切り替える置き換え．コードブロックの中の `- [ ]` は，ただの文字として扱う．
    public static func toggleCheckboxIfHit(
        at charIndex: Int,
        in text: String
    ) -> (replaceRange: NSRange, replacement: String)? {
        let ns = text as NSString
        guard charIndex >= 0 && charIndex < ns.length else { return nil }
        // クリックした文字の近くに `[` がなければ，全体を調べない．
        let boxLength = 3
        let nearby = NSRange(location: max(0, charIndex - boxLength + 1), length: min(charIndex + 1, boxLength))
        guard ns.range(of: "[", range: nearby).location != NSNotFound else { return nil }

        for line in MarkdownParser.outline(of: text) where line.offset <= charIndex {
            guard case .item(.checkbox(_, let offset), _) = line.role,
                  (offset..<(offset + boxLength)).contains(charIndex),
                  let toggle = MarkdownParser.checkboxToggle(at: offset, in: text)
            else { continue }
            return (toggle.range, toggle.replacement)
        }
        return nil
    }

    /// 書き換えで実際に変わる部分．同じ文章なら nil．
    /// 全体を置き換えると，長いメモでは表示の計算に時間がかかり，⌘Z でも離れた場所まで選ばれる．
    static func changedPart(from old: String, to new: String) -> (range: NSRange, replacement: String)? {
        let oldUnits = Array(old.utf16)
        let newUnits = Array(new.utf16)
        // String の == は，濁点を分けて書いた文字も同じとみなすため，使わない．
        guard oldUnits != newUnits else { return nil }
        let shared = min(oldUnits.count, newUnits.count)
        var start = 0
        while start < shared, oldUnits[start] == newUnits[start] { start += 1 }
        var tail = 0
        while tail < shared - start, oldUnits[oldUnits.count - 1 - tail] == newUnits[newUnits.count - 1 - tail] { tail += 1 }

        // 絵文字や濁点の付いた文字の途中で分けない．
        let texts = [old as NSString, new as NSString]
        func boundary(before index: Int) -> Int {
            texts.map { index < $0.length ? $0.rangeOfComposedCharacterSequence(at: index).location : index }.min() ?? index
        }
        while boundary(before: start) < start { start = boundary(before: start) }
        while tail > 0, texts.contains(where: {
            $0.rangeOfComposedCharacterSequence(at: $0.length - tail).location != $0.length - tail
        }) {
            tail -= 1
        }
        let range = NSRange(location: start, length: oldUnits.count - tail - start)
        let replacement = texts[1].substring(with: NSRange(location: start, length: newUnits.count - tail - start))
        return (range, replacement)
    }

    public static func appleScriptStringLiteral(_ value: String) -> String {
        let normalized = value
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
        let quotedParts = lines.map { part -> String in
            let escaped = String(part)
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(escaped)\""
        }
        return quotedParts.joined(separator: " & linefeed & ")
    }

    public static func sanitizeExportFilename(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\\0\n\r\t")
        let cleaned = raw
            .components(separatedBy: invalid)
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty {
            return "QuickMemo"
        }
        return String(cleaned.prefix(64))
    }

    private static func firstMatch(_ pattern: String, in text: String) -> NSTextCheckingResult? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.firstMatch(in: text, range: range)
    }
}
