// ⚠️ 未在本机编译，需在 Mac/Xcode 验证
// RestoreUseCase.swift — 查看（内存解密不落盘）与下载（写系统相册）两条路径
// 对齐方案 §4.3.2

import Foundation
import Photos
import CryptoKit
import PhotoVaultCore

enum RestoreError: Error {
    case noLocalMeta(String)
}

struct RestoreUseCase {
    let signer: Signing
    let storage: Storing
    let localDB: LocalStoring
    let photoLibrary: PhotoWriting

    /// 查看：解密到内存，返回 UIImage/AVPlayer 可用的 Data，不写相册
    func viewInMemory(contentHash: String, mk: SymmetricKey) async throws -> Data {
        guard let rec = try localDB.asset(contentHash: contentHash) else {
            throw RestoreError.noLocalMeta(contentHash)
        }
        let signed = try await signer.sign(op: "get", key: rec.remoteKey, ttl: 300)
        let blob = try await storage.download(from: signed.url)
        return try openObject(mk: mk, blob: blob)
    }

    /// 下载到手机：解密后写入系统相册（显式调用，非默认行为）
    @discardableResult
    func downloadToPhotos(contentHash: String, mk: SymmetricKey) async throws -> PHAsset {
        let plain = try await viewInMemory(contentHash: contentHash, mk: mk)
        return try await photoLibrary.saveToPhotoLibrary(data: plain)
    }
}

protocol PhotoWriting {
    func saveToPhotoLibrary(data: Data) async throws -> PHAsset
}
