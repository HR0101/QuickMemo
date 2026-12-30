import CryptoKit
import Foundation
import Security

/// Mac に保存するメモと送信履歴の暗号化．
public struct MemoCipher: Sendable {
    /// 設定ではなくファイルの中身で，暗号化されているかを見分ける．
    private static let header = Data("QuickMemo encrypted file 1\n".utf8)

    private let key: SymmetricKey

    public init(key: Data) {
        self.key = SymmetricKey(data: key)
    }

    public static func makeKey() -> Data {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    public static func isSealed(_ data: Data) -> Bool {
        data.starts(with: header)
    }

    public static func isSealedFile(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: header.count)) == header
    }

    public func seal(_ data: Data) throws -> Data {
        guard let sealed = try AES.GCM.seal(data, using: key, authenticating: Self.header).combined else {
            throw CocoaError(.fileWriteUnknown)
        }
        return Self.header + sealed
    }

    /// 書き換えられた内容と，別の鍵で暗号化した内容では失敗する．
    public func open(_ data: Data) throws -> Data {
        let box = try AES.GCM.SealedBox(combined: Data(data.dropFirst(Self.header.count)))
        return try AES.GCM.open(box, using: key, authenticating: Self.header)
    }
}

/// 暗号化の鍵を置く場所．
public protocol MemoKeyStore: Sendable {
    /// 鍵がなければ nil．
    func load() throws -> Data?
    func save(_ key: Data) throws
    func delete() throws
}

public enum MemoKeyError: LocalizedError, Equatable {
    /// 暗号化したファイルがあるのに，鍵がない．
    case missing
    /// 利用者が許可しなかったか，キーチェーンがロックされている．
    case denied
    case failed(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .missing:
            return L10n.tr(
                ja: "暗号化の鍵がキーチェーンにないため，保存したメモを開けません",
                en: "The encryption key is not in your keychain, so saved memos cannot be opened"
            )
        case .denied:
            return L10n.tr(
                ja: "キーチェーンの使用が許可されていないため，暗号化の鍵を使えません",
                en: "Keychain access was not allowed, so the encryption key cannot be used"
            )
        case .failed(let status):
            let detail = SecCopyErrorMessageString(status, nil) as String? ?? ""
            return L10n.tr(
                ja: "キーチェーンを使えません（\(status)）\(detail)", en: "The keychain could not be used (\(status)) \(detail)"
            )
        }
    }
}

/// ログインキーチェーンに鍵を置く．
/// アドホック署名のアプリはビルドごとに別のアプリとみなされるため，更新した後は macOS が使用の許可を求める．
public struct KeychainMemoKeyStore: MemoKeyStore {
    public static let defaultService = "io.github.hr0101.quickmemo"
    private static let account = "memo-encryption-key"

    private let service: String

    public init(service: String = defaultService) {
        self.service = service
    }

    private var query: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: Self.account,
            // iCloud キーチェーンで，ほかの Mac に送らない．
            kSecAttrSynchronizable: false,
        ]
    }

    public func load() throws -> Data? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try Self.check(status)
        return result as? Data
    }

    public func save(_ key: Data) throws {
        let attributes: [CFString: Any] = [
            kSecValueData: key,
            kSecAttrLabel: "QuickMemo",
            kSecAttrDescription: L10n.tr(ja: "メモの暗号化の鍵", en: "memo encryption key"),
        ]
        try Self.check(SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil))
    }

    public func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound { try Self.check(status) }
    }

    private static func check(_ status: OSStatus) throws {
        switch status {
        case errSecSuccess: return
        case errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed, errSecInteractionRequired:
            throw MemoKeyError.denied
        default: throw MemoKeyError.failed(status)
        }
    }
}
