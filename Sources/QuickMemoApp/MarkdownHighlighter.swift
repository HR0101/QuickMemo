import AppKit
import Foundation

@MainActor
enum MarkdownHighlighter {
    private static let headingRegex = try? NSRegularExpression(pattern: #"^(#{1,6})\s+(.+)$"#, options: [.anchorsMatchLines])
    private static let quoteRegex = try? NSRegularExpression(pattern: #"^>\s?.*$"#, options: [.anchorsMatchLines])
    private static let bulletRegex = try? NSRegularExpression(pattern: #"^[ \t]*([-*]|\d+\.)\s+"#, options: [.anchorsMatchLines])
    private static let uncheckedBoxRegex = try? NSRegularExpression(pattern: #"^[ \t]*[-*]\s+(\[ \])"#, options: [.anchorsMatchLines])
    private static let checkedLineRegex = try? NSRegularExpression(pattern: #"^[ \t]*[-*]\s+(\[[xX]\])\s*(.*)$"#, options: [.anchorsMatchLines])
    private static let inlineCodeRegex = try? NSRegularExpression(pattern: #"`[^`\n]+`"#)
    private static let boldRegex = try? NSRegularExpression(pattern: #"\*\*[^*\n]+\*\*"#)
    private static let codeBlockRegex = try? NSRegularExpression(pattern: #"```[^\n]*\n[\s\S]*?```"#)

    static func apply(to textView: NSTextView, style: MemoStyle, baseFontSize: CGFloat) {
        guard !textView.hasMarkedText(), let storage = textView.textStorage else { return }
        let length = storage.length
        guard length > 0 else { return }

        let fullRange = NSRange(location: 0, length: length)
        let text = storage.string

        let monoFont = style.codeFont(size: baseFontSize)

        storage.beginEditing()
        defer { storage.endEditing() }

        storage.removeAttribute(.strikethroughStyle, range: fullRange)
        storage.removeAttribute(.backgroundColor, range: fullRange)
        storage.removeAttribute(.strokeWidth, range: fullRange)
        storage.addAttributes(style.textAttributes(size: baseFontSize), range: fullRange)
        storage.addAttributes([
            .foregroundColor: style.ink,
            .paragraphStyle: style.paragraphStyle(fontSize: baseFontSize),
        ], range: fullRange)

        // Blockquotes
        quoteRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            storage.addAttribute(.foregroundColor, value: style.secondaryInk, range: match.range)
        }

        // Headings
        headingRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            let hashesRange = match.range(at: 1)
            let level = hashesRange.length
            let bonus: CGFloat = level == 1 ? 3 : (level == 2 ? 1.5 : 0.5)
            storage.addAttributes(style.textAttributes(size: baseFontSize + bonus, isBold: true), range: match.range)
            storage.addAttribute(.foregroundColor, value: style.heading, range: match.range)
            storage.addAttribute(.foregroundColor, value: style.headingMark, range: hashesRange)
        }

        // Bold
        boldRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            storage.addAttributes(style.textAttributes(size: baseFontSize, isBold: true), range: match.range)
        }

        // Bullets
        bulletRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            storage.addAttribute(.foregroundColor, value: style.secondaryInk, range: match.range(at: 1))
        }

        // Unchecked checkboxes
        uncheckedBoxRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            let boxRange = match.range(at: 1)
            applyCode([.font: monoFont, .foregroundColor: style.accent], to: storage, range: boxRange)
        }

        // Checked lines
        checkedLineRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            let boxRange = match.range(at: 1)
            let bodyRange = match.range(at: 2)
            applyCode([.font: monoFont, .foregroundColor: style.done], to: storage, range: boxRange)
            if bodyRange.length > 0 {
                storage.addAttributes([
                    .foregroundColor: style.secondaryInk,
                    .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                ], range: bodyRange)
            }
        }

        // Inline code
        let code: [NSAttributedString.Key: Any] = [
            .font: monoFont, .backgroundColor: style.editorCodeBackground,
        ]
        inlineCodeRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            applyCode(code, to: storage, range: match.range)
        }

        // Fenced code blocks
        codeBlockRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            applyCode(code, to: storage, range: match.range)
        }
    }

    /// 等幅の文字にする．見出しや太字の中でも，線は太くしない．
    private static func applyCode(
        _ attributes: [NSAttributedString.Key: Any], to storage: NSTextStorage, range: NSRange
    ) {
        storage.removeAttribute(.strokeWidth, range: range)
        storage.addAttributes(attributes, range: range)
    }
}
