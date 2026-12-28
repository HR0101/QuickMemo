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

    static func apply(to textView: NSTextView, baseFontSize: CGFloat) {
        guard !textView.hasMarkedText(), let storage = textView.textStorage else { return }
        let length = storage.length
        guard length > 0 else { return }

        let fullRange = NSRange(location: 0, length: length)
        let text = storage.string

        let baseFont = NSFont.systemFont(ofSize: baseFontSize)
        // semibold では，日本語の文字が標準とほとんど同じ太さになる．
        let boldFont = NSFont.systemFont(ofSize: baseFontSize, weight: .bold)
        let monoFont = NSFont.monospacedSystemFont(ofSize: max(10, baseFontSize - 0.5), weight: .regular)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 4

        storage.beginEditing()
        defer { storage.endEditing() }

        storage.removeAttribute(.strikethroughStyle, range: fullRange)
        storage.removeAttribute(.backgroundColor, range: fullRange)
        storage.addAttributes([
            .font: baseFont,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraphStyle,
        ], range: fullRange)

        // Blockquotes
        quoteRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: match.range)
        }

        // Headings
        headingRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            let hashesRange = match.range(at: 1)
            let level = hashesRange.length
            let bonus: CGFloat = level == 1 ? 3 : (level == 2 ? 1.5 : 0.5)
            let hFont = NSFont.systemFont(ofSize: baseFontSize + bonus, weight: .bold)
            storage.addAttribute(.font, value: hFont, range: match.range)
            storage.addAttribute(.foregroundColor, value: NSColor.controlAccentColor, range: hashesRange)
        }

        // Bold
        boldRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            storage.addAttribute(.font, value: boldFont, range: match.range)
        }

        // Bullets
        bulletRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: match.range(at: 1))
        }

        // Unchecked checkboxes
        uncheckedBoxRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            let boxRange = match.range(at: 1)
            storage.addAttributes([
                .font: monoFont,
                .foregroundColor: NSColor.controlAccentColor,
            ], range: boxRange)
        }

        // Checked lines
        checkedLineRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            let boxRange = match.range(at: 1)
            let bodyRange = match.range(at: 2)
            storage.addAttributes([
                .font: monoFont,
                .foregroundColor: NSColor.systemGreen,
            ], range: boxRange)
            if bodyRange.length > 0 {
                storage.addAttributes([
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                ], range: bodyRange)
            }
        }

        // Inline code
        let codeBg = NSColor.quaternaryLabelColor.withAlphaComponent(0.22)
        inlineCodeRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            storage.addAttributes([
                .font: monoFont,
                .backgroundColor: codeBg,
            ], range: match.range)
        }

        // Fenced code blocks
        codeBlockRegex?.enumerateMatches(in: text, range: fullRange) { match, _, _ in
            guard let match else { return }
            storage.addAttributes([
                .font: monoFont,
                .backgroundColor: codeBg,
            ], range: match.range)
        }
    }
}
