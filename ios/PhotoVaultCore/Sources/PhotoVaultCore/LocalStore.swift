// ⚠️ 未在本机编译（Windows 无 Swift），需在 macOS runner / Xcode 验证
// 本地元数据仓库 + Keychain 包装。Foundation/Security 跨平台可用。

import Foundation
import Security

public protocol LocalStoring {
    func asset(contentHash: String) throws -> AssetRecord?
    func save(_ record: AssetRecord) throws
    func pendingUploads() throws -> [AssetRecord]
    func allAssets() throws -> [AssetRecord]
}

/// FileManager + JSON 简易仓库（MVP 无外部依赖）
public final class FileLocalStore: LocalStoring {
    private let fileURL: URL
    private var cache: [String: AssetRecord] = [:]

    public init(fileURL: URL? = nil) throws {
        if let fileURL { self.fileURL = fileURL }
        else {
            let dir = try FileManager.default.url(for: .documentDirectory,
                                                  in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
            self.fileURL = dir.appendingPathComponent("assets.json")
        }
        if FileManager.default.fileExists(atPath: self.fileURL.path) {
            let data = try Data(contentsOf: self.fileURL)
            let list = try JSONDecoder().decode([AssetRecord].self, from: data)
            for rec in list { cache[rec.contentHash] = rec }
        }
    }

    public func asset(contentHash: String) throws -> AssetRecord? { cache[contentHash] }

    public func save(_ record: AssetRecord) throws {
        cache[record.contentHash] = record
        try JSONEncoder().encode(Array(cache.values)).write(to: fileURL, options: .atomic)
    }

    public func pendingUploads() throws -> [AssetRecord] {
        cache.values.filter { $0.uploadedAt == nil }
    }

    public func allAssets() throws -> [AssetRecord] {
        Array(cache.values)
    }
}

/// Keychain 包装：MK / 恢复包 / Worker 配置（地址+token），绝不放 UserDefaults
public struct KeychainStore {
    public enum Key: String {
        case masterKeySeed = "photovault.mk"
        case workerToken = "photovault.worker.token"
        case workerBaseURL = "photovault.worker.baseurl"
        case recoveryPack = "photovault.recovery.pack"
    }

    @discardableResult
    public static func save(_ data: Data, for key: Key) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key.rawValue,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        SecItemDelete(query as CFDictionary)
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    public static func read(_ key: Key) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    @discardableResult
    public static func delete(_ key: Key) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key.rawValue,
        ]
        return SecItemDelete(query as CFDictionary) == errSecSuccess
    }
}
