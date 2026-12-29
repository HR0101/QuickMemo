import Foundation

public enum L10n {
    public static var isJapanese: Bool {
        if let override = ProcessInfo.processInfo.environment["QUICK_MEMO_LANG"]?.lowercased() {
            if override.hasPrefix("ja") { return true }
            if override.hasPrefix("en") { return false }
        }
        return Locale.preferredLanguages.first?.lowercased().hasPrefix("ja") == true
    }

    public static func tr(ja: String, en: String) -> String {
        isJapanese ? ja : en
    }

    public static func charCount(_ count: Int) -> String {
        isJapanese ? "\(count)文字" : "\(count) chars"
    }

    public static func lineCount(_ count: Int) -> String {
        isJapanese ? "\(count)行" : count == 1 ? "1 line" : "\(count) lines"
    }
}
