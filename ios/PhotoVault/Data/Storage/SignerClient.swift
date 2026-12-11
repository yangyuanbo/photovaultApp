// ⚠️ 未在本机编译，需在 Mac/Xcode 验证
// SignerClient.swift — 向 Cloudflare Worker 请求短时效预签名 URL，直连 R2。
// 对齐 packages/worker/src/index.ts 的 /sign?op=&key=&ttl= 契约。

import Foundation

enum SignerError: Error, LocalizedError {
    case invalidKey
    case unauthorized
    case serverError(Int)
    case decodeFailed

    var errorDescription: String? {
        switch self {
        case .invalidKey: return "对象 key 不合法"
        case .unauthorized: return "签名服务未授权（检查 App Token）"
        case .serverError(let c): return "签名服务错误：HTTP \(c)"
        case .decodeFailed: return "签名响应解析失败"
        }
    }
}

struct SignResponse: Decodable {
    let url: URL
    let key: String
    let expiresIn: Int
    let method: String
}

protocol Signing {
    func sign(op: String, key: String, ttl: Int) async throws -> SignResponse
}

/// 生产实现：调用 Worker。/auth token 从 Keychain 读取，不硬编码。
struct WorkerSigner: Signing {
    let baseURL: URL
    let tokenProvider: () -> String?

    func sign(op: String, key: String, ttl: Int) async throws -> SignResponse {
        guard var comps = URLComponents(url: baseURL.appendingPathComponent("sign"), resolvingAgainstBaseURL: false) else {
            throw SignerError.invalidKey
        }
        comps.queryItems = [
            URLQueryItem(name: "op", value: op),
            URLQueryItem(name: "key", value: key),
            URLQueryItem(name: "ttl", value: String(ttl)),
        ]
        guard let url = comps.url else { throw SignerError.invalidKey }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        guard let token = tokenProvider(), !token.isEmpty else { throw SignerError.unauthorized }
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw SignerError.decodeFailed }
        switch http.statusCode {
        case 200:
            do { return try JSONDecoder().decode(SignResponse.self, from: data) }
            catch { throw SignerError.decodeFailed }
        case 401: throw SignerError.unauthorized
        default:  throw SignerError.serverError(http.statusCode)
        }
    }
}
