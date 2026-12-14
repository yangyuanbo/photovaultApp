// ⚠️ 未在本机编译，需在 Mac/Xcode 验证
// StorageClient.swift — 用预签名 URL 直传/下载 R2，不经业务服务器。
// 大文件 >50MB 走分片（AWS SigV4 分片预签名，V2 完整实现；MVP 先单 PUT + 进度）。

import Foundation

enum StorageError: Error, LocalizedError {
    case uploadFailed(Int)
    case downloadFailed(Int)
    case tooLargeForMVP

    var errorDescription: String? {
        switch self {
        case .uploadFailed(let c): return "上传失败：HTTP \(c)"
        case .downloadFailed(let c): return "下载失败：HTTP \(c)"
        case .tooLargeForMVP: return "文件过大，MVP 暂不支持（需分片上传）"
        }
    }
}

struct TransferProgress {
    let fraction: Float
    let bytesSent: Int64
    let bytesTotal: Int64
}

protocol Storing {
    func upload(data: Data, to signedURL: URL, progress: ((TransferProgress) -> Void)?) async throws -> String
    func download(from signedURL: URL) async throws -> Data
}

/// URLSession 直传实现
struct R2StorageClient: Storing {
    static let mvpSinglePutLimit = 50 * 1024 * 1024

    func upload(data: Data, to signedURL: URL, progress: ((TransferProgress) -> Void)?) async throws -> String {
        guard data.count <= Self.mvpSinglePutLimit else { throw StorageError.tooLargeForMVP }
        var req = URLRequest(url: signedURL)
        req.httpMethod = "PUT"
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")

        let delegate = ProgressDelegate(progress: progress, total: Int64(data.count))
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        let (_, resp) = try await session.upload(for: req, from: data)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw StorageError.uploadFailed((resp as? HTTPURLResponse)?.statusCode ?? -1)
        }
        // ETag 带引号，去掉。用 allHeaderFields 兼容所有 iOS 版本（headers 属性需较新 SDK）
        let etag = http.allHeaderFields["ETag"] as? String
              ?? http.allHeaderFields["etag"] as? String
              ?? ""
        return etag.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }

    func download(from signedURL: URL) async throws -> Data {
        let (data, resp) = try await URLSession.shared.data(from: signedURL)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw StorageError.downloadFailed((resp as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return data
    }
}

// MARK: - 上传进度代理
private final class ProgressDelegate: NSObject, URLSessionTaskDelegate {
    let progress: ((TransferProgress) -> Void)?
    let total: Int64
    init(progress: ((TransferProgress) -> Void)?, total: Int64) {
        self.progress = progress
        self.total = total
    }
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        progress?(TransferProgress(
            fraction: total > 0 ? Float(totalBytesSent) / Float(total) : 0,
            bytesSent: totalBytesSent,
            bytesTotal: total
        ))
    }
}
