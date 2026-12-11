// ⚠️ 未在本机编译，需在 Mac/Xcode 验证
// BackupUseCase.swift — 上传主流程（方案 §4.3 + §4.1.1 步骤 ①~⑥）
// 流程：读相册 → 算 hash → 本地加密 → 请求签名 → 直传 R2 → 写本地元数据

import Foundation
import Photos
import CryptoKit
import PhotoVaultCore

struct BackupResult {
    let assetId: String
    let remoteKey: String
    let etag: String
    let versionId: String
    let encryptedSize: Int
}

protocol BackingUp {
    func backup(asset: PHAsset, mk: SymmetricKey, onlyWiFi: Bool) async throws -> BackupResult
}

struct BackupUseCase: BackingUp {
    let photoLibrary: PhotoFetching
    let signer: Signing
    let storage: Storing
    let localDB: LocalStoring

    func backup(asset: PHAsset, mk: SymmetricKey, onlyWiFi: Bool) async throws -> BackupResult {
        // 1. 取原图数据（HEIC/ProRAW 原样，不转码）
        let raw = try await photoLibrary.fetchOriginalData(for: asset)
        let hash = sha256Hex(raw)
        let mime = photoLibrary.mimeType(for: asset)
        let key = makeRemoteKey(hash: hash, mime: mime)

        // 2. 去重：已上传且未变则跳过
        if let existing = try localDB.asset(contentHash: hash), existing.uploadedAt != nil {
            return BackupResult(assetId: asset.localIdentifier,
                                remoteKey: existing.remoteKey,
                                etag: existing.etag,
                                versionId: existing.versionId,
                                encryptedSize: existing.encryptedSize)
        }

        // 3. 本地信封加密（明文不出设备）
        let sealed = try sealObject(mk: mk, plaintext: raw)

        // 4. 请求短时效上传凭证
        let signed = try await signer.sign(op: "put", key: key, ttl: 600)

        // 5. 直传 R2
        let etag = try await storage.upload(data: sealed, to: signed.url, progress: nil)

        // 6. 写本地元数据（上传成功后才标记可删本地）
        let rec = createAssetRecord(phAssetId: asset.localIdentifier,
                                    filename: photoLibrary.filename(for: asset),
                                    mime: mime, size: raw.count, contentHash: hash)
        let uploaded = markUploaded(rec: rec, meta: UploadedMeta(
            remoteKey: key, etag: etag, versionId: "", encryptedSize: sealed.count))
        try localDB.save(uploaded)

        return BackupResult(assetId: asset.localIdentifier, remoteKey: key,
                            etag: etag, versionId: "", encryptedSize: sealed.count)
    }
}

// MARK: - 依赖协议（对象模型纯函数见 ObjectModel.swift）
protocol PhotoFetching {
    func fetchOriginalData(for asset: PHAsset) async throws -> Data
    func mimeType(for asset: PHAsset) -> String
    func filename(for asset: PHAsset) -> String
}
