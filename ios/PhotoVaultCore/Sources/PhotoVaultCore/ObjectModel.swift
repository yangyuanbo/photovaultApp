// ⚠️ 未在本机编译（Windows 无 Swift），需在 macOS runner / Xcode 验证
// 对齐 packages/core/src/object.ts；提供 BackupUseCase / RestoreUseCase 依赖的纯函数。

import Foundation
import CryptoKit

public struct AssetRecord: Codable, Equatable {
    public let phAssetId: String
    public let filename: String
    public let mime: String
    public let size: Int
    public let contentHash: String
    public let remoteKey: String
    public let etag: String
    public let versionId: String
    public let encryptedSize: Int
    public let uploadedAt: String?
    public let localPresent: Bool

    public init(phAssetId: String, filename: String, mime: String, size: Int,
                contentHash: String, remoteKey: String, etag: String, versionId: String,
                encryptedSize: Int, uploadedAt: String?, localPresent: Bool) {
        self.phAssetId = phAssetId; self.filename = filename; self.mime = mime
        self.size = size; self.contentHash = contentHash; self.remoteKey = remoteKey
        self.etag = etag; self.versionId = versionId; self.encryptedSize = encryptedSize
        self.uploadedAt = uploadedAt; self.localPresent = localPresent
    }
}

public struct UploadedMeta {
    public let remoteKey: String
    public let etag: String
    public let versionId: String
    public let encryptedSize: Int

    public init(remoteKey: String, etag: String, versionId: String, encryptedSize: Int) {
        self.remoteKey = remoteKey; self.etag = etag
        self.versionId = versionId; self.encryptedSize = encryptedSize
    }
}

/// SHA-256 → 64 位小写十六进制，与 TS sha256Hex 一致
public func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

private func mimeExtension(_ mime: String) -> String {
    switch mime {
    case "image/heic": return "heic"
    case "image/heif": return "heif"
    case "image/jpeg": return "jpg"
    case "image/png": return "png"
    case "video/mp4": return "mp4"
    case "video/quicktime": return "mov"
    default: return "bin"
    }
}

/// remote key: media/<hash前2位>/<hash>.<ext>，与 TS makeRemoteKey 一致
public func makeRemoteKey(hash: String, mime: String) -> String {
    "media/\(hash.prefix(2))/\(hash).\(mimeExtension(mime))"
}

public func isSafeRemoteKey(_ key: String) -> Bool {
    let pattern = #"^media/[0-9a-f]{2}/[0-9a-f]{64}\.[a-z0-9]+$"#
    guard let re = try? NSRegularExpression(pattern: pattern),
          re.firstMatch(in: key, range: NSRange(key.startIndex..., in: key)) != nil else { return false }
    let bucket = String(key.dropFirst("media/".count).prefix(2))
    let hash = String(key.split(separator: "/").last?.split(separator: ".").first ?? "")
    return hash.hasPrefix(bucket)
}

public func createAssetRecord(phAssetId: String, filename: String, mime: String,
                              size: Int, contentHash: String) -> AssetRecord {
    AssetRecord(phAssetId: phAssetId, filename: filename, mime: mime, size: size,
                contentHash: contentHash, remoteKey: "", etag: "", versionId: "",
                encryptedSize: 0, uploadedAt: nil, localPresent: true)
}

public func markUploaded(rec: AssetRecord, meta: UploadedMeta) -> AssetRecord {
    AssetRecord(phAssetId: rec.phAssetId, filename: rec.filename, mime: rec.mime,
                size: rec.size, contentHash: rec.contentHash,
                remoteKey: meta.remoteKey, etag: meta.etag, versionId: meta.versionId,
                encryptedSize: meta.encryptedSize,
                uploadedAt: ISO8601DateFormatter().string(from: Date()),
                localPresent: rec.localPresent)
}

public func markLocalRemoved(rec: AssetRecord) -> AssetRecord {
    AssetRecord(phAssetId: rec.phAssetId, filename: rec.filename, mime: rec.mime,
                size: rec.size, contentHash: rec.contentHash, remoteKey: rec.remoteKey,
                etag: rec.etag, versionId: rec.versionId, encryptedSize: rec.encryptedSize,
                uploadedAt: rec.uploadedAt, localPresent: false)
}
