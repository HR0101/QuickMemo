import Foundation

/// 保存すると危険な情報の種類．
public enum SecretKind: String, CaseIterable, Sendable {
    case privateKey
    case jwt
    case aws
    case github
    case gitlab
    case slack
    case google
    case stripe
    case npm
    case huggingFace
    case ai

    public var displayName: String {
        switch self {
        case .privateKey: return L10n.tr(ja: "秘密鍵", en: "private key")
        case .jwt: return L10n.tr(ja: "JWT（認証トークン）", en: "JWT")
        case .aws: return L10n.tr(ja: "AWS のアクセスキー", en: "AWS access key")
        case .github: return L10n.tr(ja: "GitHub のトークン", en: "GitHub token")
        case .gitlab: return L10n.tr(ja: "GitLab のトークン", en: "GitLab token")
        case .slack: return L10n.tr(ja: "Slack のトークン", en: "Slack token")
        case .google: return L10n.tr(ja: "Google の API キー", en: "Google API key")
        case .stripe: return L10n.tr(ja: "Stripe の本番キー", en: "Stripe live key")
        case .npm: return L10n.tr(ja: "npm のトークン", en: "npm token")
        case .huggingFace: return L10n.tr(ja: "Hugging Face のトークン", en: "Hugging Face token")
        case .ai: return L10n.tr(ja: "AI サービスの API キー", en: "AI service API key")
        }
    }
}

/// 形式が決まっている API キーや秘密鍵を，端末の中だけで探す．
/// 間違えるとメモが保存されなくなるため，「password=…」のような，形式が決まっていないものは対象にしない．
public enum SecretDetector {
    // 日本語の文章に続けて書かれたキーも見つけるため，単語の区切りは ASCII だけで判断する．
    private static let wordStart = "(?<![A-Za-z0-9_-])"

    private static let sources: [(kind: SecretKind, pattern: String)] = [
        (.privateKey, "-----BEGIN (?:[A-Z0-9]+ ){0,3}PRIVATE KEY(?: BLOCK)?-----"),
        (.jwt, wordStart + #"eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"#),
        (.aws, wordStart + "(?:AKIA|ASIA)[A-Z2-7]{16}(?![A-Za-z0-9])"),
        (.aws, #"(?i:aws_?secret_?access_?key)["']?\s{0,3}[=:]\s{0,3}["']?[A-Za-z0-9/+]{40}(?![A-Za-z0-9/+=])"#),
        (.github, wordStart + "gh[pousr]_[A-Za-z0-9]{36}"),
        (.github, wordStart + "github_pat_[A-Za-z0-9_]{60}"),
        (.gitlab, wordStart + "glpat-[A-Za-z0-9_-]{20}"),
        (.slack, wordStart + "xox[abeoprs]-[A-Za-z0-9-]{20}"),
        (.slack, "hooks\\.slack\\.com/services/T[A-Z0-9]{6,}/B[A-Z0-9]{6,}/[A-Za-z0-9]{20}"),
        (.google, wordStart + "AIza[A-Za-z0-9_-]{35}"),
        (.stripe, wordStart + "[sr]k_live_[A-Za-z0-9]{16}"),
        (.npm, wordStart + "npm_[A-Za-z0-9]{36}"),
        (.huggingFace, wordStart + "hf_[A-Za-z0-9]{34}"),
        // 「sk-」で始まる CSS のクラス名などと区別するため，続く形式まで確かめる．
        (.ai, wordStart + "sk-(?:ant|proj|svcacct|admin|or-v1)-[A-Za-z0-9_-]{20}"),
        (.ai, wordStart + "sk-[A-Za-z0-9]{32}"),
    ]

    private static let patterns: [(kind: SecretKind, regex: NSRegularExpression)] = sources.compactMap { source in
        (try? NSRegularExpression(pattern: source.pattern)).map { (source.kind, $0) }
    }

    /// 最初に見つかった種類を返す．
    public static func find(in text: String) -> SecretKind? {
        let range = NSRange(text.startIndex..., in: text)
        return patterns.first { $0.regex.firstMatch(in: text, range: range) != nil }?.kind
    }
}
