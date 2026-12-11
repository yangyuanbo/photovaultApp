// ⚠️ 未在本机编译，需在 Mac/Xcode 验证（本机 Windows 无 Swift 工具链）
// PhotoLibraryService.swift — PhotoFetching + PhotoWriting 的真实 PHPhotoLibrary 实现
// 对齐方案 §4.5：有限照片权限、Live Photo、iCloud 占位图、写入相册

import Foundation
import Photos
import PhotoVaultCore

/// 相册读 + 写的具体实现
final class PhotoLibraryService: PhotoFetching, PhotoWriting {

    // MARK: - PhotoFetching

    /// 取原图 Data。HEIC/ProRAW 原样返回，不转码。
    func fetchOriginalData(for asset: PHAsset) async throws -> Data {
        let options = PHImageRequestOptions()
        options.version = .original
        options.deliveryMode = .highQualityFormat
        options.isSynchronous = false
        options.resizeMode = .none
        options.isNetworkAccessAllowed = true   // iCloud 占位图允许下载原图

        return try await withCheckedThrowingContinuation { continuation in
            PHImageManager.default().requestImageDataAndOrientation(
                for: asset,
                options: options
            ) { data, _, _, info in
                if let data {
                    continuation.resume(returning: data)
                    return
                }
                // iCloud 下载中 → 等 progress 完成再次请求；这里先返回错误由上层重试
                let err = info?[PHImageErrorKey] as? Error
                continuation.resume(throwing: err ?? PhotoLibError.fetchFailed(asset.localIdentifier))
            }
        }
    }

    func mimeType(for asset: PHAsset) -> String {
        // 通过文件名后缀推断 mime；视频统一 quicktime/mp4
        let ext = (filename(for: asset) as NSString).pathExtension.lowercased()
        switch ext {
        case "heic": return "image/heic"
        case "heif": return "image/heif"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "mp4": return "video/mp4"
        case "mov": return "video/quicktime"
        default: return "application/octet-stream"
        }
    }

    func filename(for asset: PHAsset) -> String {
        if let name = asset.value(forKey: "filename") as? String { return name }
        return "\(asset.localIdentifier).bin"
    }

    // MARK: - PhotoWriting

    /// 把解密后的明文保存到系统相册
    @discardableResult
    func saveToPhotoLibrary(data: Data) async throws -> PHAsset {
        // 判断是图片还是视频：PNG/JPEG/HEIC 头
        let isImage = data.starts(with: [0x89, 0x50, 0x4E, 0x47])   // PNG
                   || data.starts(with: [0xFF, 0xD8, 0xFF])          // JPEG
                   || String(data: data.prefix(12), encoding: .ascii)?.contains("ftypheic") == true

        return try await withCheckedThrowingContinuation { continuation in
            var placeholder: PHObjectPlaceholder?
            PHPhotoLibrary.shared().performChanges {
                let req = PHAssetCreationRequest.forAsset()
                req.addResource(with: isImage ? .photo : .video, data: data, options: nil)
                placeholder = req.placeholderForCreatedAsset
            } completionHandler: { success, error in
                guard success, let placeholder else {
                    continuation.resume(throwing: error ?? PhotoLibError.saveFailed)
                    return
                }
                // 用 placeholder 取回真实 PHAsset
                let result = PHAsset.fetchAssets(withLocalIdentifiers: [placeholder.localIdentifier], options: nil)
                if let asset = result.firstObject {
                    continuation.resume(returning: asset)
                } else {
                    continuation.resume(throwing: PhotoLibError.saveFailed)
                }
            }
        }
    }
}

enum PhotoLibError: Error, LocalizedError {
    case fetchFailed(String)
    case saveFailed
    case permissionDenied

    var errorDescription: String? {
        switch self {
        case .fetchFailed(let id): return "读取相册失败: \(id)"
        case .saveFailed: return "保存照片失败"
        case .permissionDenied: return "相册权限被拒绝，请在设置中开启"
        }
    }
}
