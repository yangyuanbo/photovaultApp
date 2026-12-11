// ⚠️ 未在本机编译（Windows 无 Swift），需在 macOS runner / Xcode 验证
// 对齐 packages/core/src/crypto.ts 的字节布局与算法，改动需同步两侧。
//
// 信封加密：KEK → MK → FK，AES-256-GCM + PBKDF2-HMAC-SHA256
// 对象布局：HEADER(8) | IV(12) | wrappedFK(60) | ciphertext(N) | TAG(16)
//
// PBKDF2 用纯 CryptoKit（HMAC-SHA256）实现，避免 CommonCrypto 的
// module-map / bridging-header 不确定性，保证 macOS 与 iOS 都能编译。

import Foundation
import CryptoKit

public enum CryptoEngineError: Error, LocalizedError, Equatable {
    case badMagic
    case unsupportedVersion
    case invalidLength
    case authenticationFailed

    public var errorDescription: String? {
        switch self {
        case .badMagic: return "对象头魔数错误"
        case .unsupportedVersion: return "不支持的版本"
        case .invalidLength: return "数据长度不合法"
        case .authenticationFailed: return "认证失败：密钥错误或数据被篡改"
        }
    }
}

public struct CryptoConstants {
    public static let headerSize = 8
    public static let ivSize = 12
    public static let wrappedFKSize = 60      // iv(12) + ct(32) + tag(16)
    public static let tagSize = 16
    public static let version: UInt8 = 1
    public static let defaultIterations = 600_000
}

// MARK: - 随机数
private func randomBytes(_ count: Int) -> Data {
    var bytes = [UInt8](repeating: 0, count: count)
    for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
    return Data(bytes)
}

// MARK: - 密钥生成与导出
public func generateMK() -> SymmetricKey { SymmetricKey(size: .bits256) }
public func generateFK() -> SymmetricKey { SymmetricKey(size: .bits256) }

/// 把 SymmetricKey 导出为 Data
public func keyData(_ key: SymmetricKey) -> Data {
    key.withUnsafeBytes { Data($0) }
}

// MARK: - PBKDF2-HMAC-SHA256（纯 CryptoKit 实现）
/// 与 Web Crypto 的 PBKDF2-SHA256 对齐：DKLen = 32B，1 个 block
private func pbkdf2HMACSHA256(password: Data, salt: Data, iterations: Int, keyLength: Int = 32) -> Data {
    // U1 = HMAC(password, salt || INT(1)_BE)
    var intent = Data([0, 0, 0, 1])
    let initial = salt + intent
    let prf = SymmetricKey(data: password)
    var u = Data(HMAC<SHA256>.authenticationCode(for: initial, using: prf))
    var t = u
    if iterations > 1 {
        for _ in 2...iterations {
            u = Data(HMAC<SHA256>.authenticationCode(for: u, using: prf))
            t = t ^ u   // Data 逐字节 XOR（自定义运算符，见下）
        }
    }
    return Data(t.prefix(keyLength))
}

/// Data 逐字节 XOR
private func ^ (lhs: Data, rhs: Data) -> Data {
    let n = min(lhs.count, rhs.count)
    var out = Data(repeating: 0, count: n)
    for i in 0..<n { out[i] = lhs[i] ^ rhs[i] }
    return out
}

/// 派生 KEK
public func deriveKEK(password: String, salt: Data, iterations: Int) -> SymmetricKey {
    SymmetricKey(data: pbkdf2HMACSHA256(
        password: Data(password.utf8),
        salt: salt,
        iterations: iterations,
        keyLength: 32
    ))
}

// MARK: - Nonce
private func nonce(from data: Data) throws -> AES.GCM.Nonce {
    try AES.GCM.Nonce(data: data)
}

// MARK: - 包裹 / 解包 FK
/// 用 MK 包裹 FK：iv(12)+ct(32)+tag(16)
public func wrapKey(mk: SymmetricKey, fk: SymmetricKey) throws -> Data {
    let ivData = randomBytes(CryptoConstants.ivSize)
    let sealed = try AES.GCM.seal(keyData(fk), using: mk, nonce: nonce(from: ivData))
    var out = Data()
    out.append(ivData)
    out.append(sealed.ciphertext)
    out.append(sealed.tag)
    guard out.count == CryptoConstants.wrappedFKSize else { throw CryptoEngineError.invalidLength }
    return out
}

public func unwrapKey(mk: SymmetricKey, wrapped: Data) throws -> SymmetricKey {
    guard wrapped.count == CryptoConstants.wrappedFKSize else { throw CryptoEngineError.invalidLength }
    let ivData = wrapped.subdata(in: 0..<CryptoConstants.ivSize)
    let ct = wrapped.subdata(in: CryptoConstants.ivSize..<(CryptoConstants.ivSize + 32))
    let tag = wrapped.subdata(in: (wrapped.count - CryptoConstants.tagSize)..<wrapped.count)
    let box = try AES.GCM.SealedBox(nonce: nonce(from: ivData), ciphertext: ct, tag: tag)
    return SymmetricKey(data: try AES.GCM.open(box, using: mk))
}

// MARK: - 对象封装 / 打开
public func sealObject(mk: SymmetricKey, plaintext: Data) throws -> Data {
    let fk = generateFK()
    let ivData = randomBytes(CryptoConstants.ivSize)
    let wrappedFK = try wrapKey(mk: mk, fk: fk)
    let sealed = try AES.GCM.seal(plaintext, using: fk, nonce: nonce(from: ivData))

    var out = Data()
    out.append(contentsOf: Array("PV".utf8))                          // 魔数 2B
    out.append(CryptoConstants.version)                                // 版本 1B
    out.append(contentsOf: [UInt8](repeating: 0, count: 5))            // 保留 5B → HEADER 8B
    out.append(ivData)                                                 // 12B
    out.append(wrappedFK)                                              // 60B
    out.append(sealed.ciphertext)                                      // N B
    out.append(sealed.tag)                                             // 16B
    return out
}

public func openObject(mk: SymmetricKey, blob: Data) throws -> Data {
    guard blob.count >= CryptoConstants.headerSize + CryptoConstants.ivSize
            + CryptoConstants.wrappedFKSize + CryptoConstants.tagSize else {
        throw CryptoEngineError.invalidLength
    }
    guard String(decoding: blob.subdata(in: 0..<2), as: UTF8.self) == "PV" else {
        throw CryptoEngineError.badMagic
    }
    guard blob[2] == CryptoConstants.version else { throw CryptoEngineError.unsupportedVersion }

    var o = CryptoConstants.headerSize
    let ivData = blob.subdata(in: o..<(o + CryptoConstants.ivSize)); o += CryptoConstants.ivSize
    let wrapped = blob.subdata(in: o..<(o + CryptoConstants.wrappedFKSize)); o += CryptoConstants.wrappedFKSize
    let tag = blob.subdata(in: (blob.count - CryptoConstants.tagSize)..<blob.count)
    let ct = blob.subdata(in: o..<(blob.count - CryptoConstants.tagSize))

    let fk = try unwrapKey(mk: mk, wrapped: wrapped)
    let box = try AES.GCM.SealedBox(nonce: nonce(from: ivData), ciphertext: ct, tag: tag)
    do {
        return try AES.GCM.open(box, using: fk)
    } catch {
        throw CryptoEngineError.authenticationFailed
    }
}

// MARK: - 恢复包
public struct RecoveryPack: Codable {
    public let v: Int
    public let kdf: String
    public let iterations: Int
    public let salt: String
    public let iv: String
    public let sealed: String

    public init(v: Int, kdf: String, iterations: Int, salt: String, iv: String, sealed: String) {
        self.v = v; self.kdf = kdf; self.iterations = iterations
        self.salt = salt; self.iv = iv; self.sealed = sealed
    }
}

public func createRecoveryPack(mk: SymmetricKey, password: String, iterations: Int = 600_000) throws -> Data {
    let salt = randomBytes(16)
    let ivData = randomBytes(CryptoConstants.ivSize)
    let kek = deriveKEK(password: password, salt: salt, iterations: iterations)
    let sealed = try AES.GCM.seal(keyData(mk), using: kek, nonce: nonce(from: ivData))
    let mkData = sealed.ciphertext + sealed.tag
    let pack = RecoveryPack(
        v: 1, kdf: "PBKDF2-HMAC-SHA256", iterations: iterations,
        salt: salt.base64EncodedString(), iv: ivData.base64EncodedString(),
        sealed: mkData.base64EncodedString()
    )
    return try JSONEncoder().encode(pack)
}

public func openRecoveryPack(_ bytes: Data, password: String) throws -> SymmetricKey {
    let pack = try JSONDecoder().decode(RecoveryPack.self, from: bytes)
    guard pack.v == 1, pack.kdf == "PBKDF2-HMAC-SHA256" else { throw CryptoEngineError.unsupportedVersion }
    guard pack.iterations >= 1000 else { throw CryptoEngineError.invalidLength }
    guard let salt = Data(base64Encoded: pack.salt),
          let ivData = Data(base64Encoded: pack.iv),
          let sealedData = Data(base64Encoded: pack.sealed),
          sealedData.count > CryptoConstants.tagSize else { throw CryptoEngineError.invalidLength }
    let kek = deriveKEK(password: password, salt: salt, iterations: pack.iterations)
    let ct = sealedData.subdata(in: 0..<(sealedData.count - CryptoConstants.tagSize))
    let tag = sealedData.subdata(in: (sealedData.count - CryptoConstants.tagSize)..<sealedData.count)
    let box = try AES.GCM.SealedBox(nonce: nonce(from: ivData), ciphertext: ct, tag: tag)
    do {
        return SymmetricKey(data: try AES.GCM.open(box, using: kek))
    } catch {
        throw CryptoEngineError.authenticationFailed
    }
}
