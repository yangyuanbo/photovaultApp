// ⚠️ 未在本机编译，将由 GitHub Actions 的 macOS runner 真编译真执行
// 对齐 packages/core/test/crypto.test.ts 的 9 个用例

import XCTest
@testable import PhotoVaultCore

final class CryptoEngineTests: XCTestCase {

    func testGenerateKeysAre32BytesAndRandom() {
        XCTAssertEqual(keyData(generateMK()).count, 32)
        XCTAssertEqual(keyData(generateFK()).count, 32)
        XCTAssertNotEqual(keyData(generateFK()), keyData(generateFK()))
    }

    func testWrapUnwrapRoundTrip() throws {
        let mk = generateMK()
        let fk = generateFK()
        let wrapped = try wrapKey(mk: mk, fk: fk)
        XCTAssertEqual(wrapped.count, CryptoConstants.wrappedFKSize)
        XCTAssertNotEqual(wrapped.subdata(in: 12..<44), keyData(fk))
        let out = try unwrapKey(mk: mk, wrapped: wrapped)
        XCTAssertEqual(keyData(out), keyData(fk))
    }

    func testUnwrapWithWrongMKFails() throws {
        let wrapped = try wrapKey(mk: generateMK(), fk: generateFK())
        XCTAssertThrowsError(try unwrapKey(mk: generateMK(), wrapped: wrapped))
    }

    func testSealOpenRoundTripAndLayout() throws {
        let mk = generateMK()
        let plain = "hello 云相册 private photo".data(using: .utf8)!
        let blob = try sealObject(mk: mk, plaintext: plain)
        let expected = CryptoConstants.headerSize + CryptoConstants.ivSize
                     + CryptoConstants.wrappedFKSize + plain.count + CryptoConstants.tagSize
        XCTAssertEqual(blob.count, expected)
        XCTAssertEqual(String(decoding: blob.subdata(in: 0..<2), as: UTF8.self), "PV")
        XCTAssertFalse(String(decoding: blob, as: UTF8.self).contains("云相册"))
        let out = try openObject(mk: mk, blob: blob)
        XCTAssertEqual(out, plain)
    }

    func testSealTwiceProducesDifferentCiphertext() throws {
        let mk = generateMK()
        let plain = "same content".data(using: .utf8)!
        let a = try sealObject(mk: mk, plaintext: plain)
        let b = try sealObject(mk: mk, plaintext: plain)
        XCTAssertNotEqual(a, b)
    }

    func testTamperedCiphertextFails() throws {
        let mk = generateMK()
        var blob = try sealObject(mk: mk, plaintext: "integrity".data(using: .utf8)!)
        let bodyStart = CryptoConstants.headerSize + CryptoConstants.ivSize + CryptoConstants.wrappedFKSize
        blob[bodyStart] ^= 0xff
        XCTAssertThrowsError(try openObject(mk: mk, blob: blob))
    }

    func testOpenWithWrongMKFails() throws {
        let blob = try sealObject(mk: generateMK(), plaintext: "x".data(using: .utf8)!)
        XCTAssertThrowsError(try openObject(mk: generateMK(), blob: blob))
    }

    func testRecoveryPackRoundTripAndWrongPassword() throws {
        let mk = generateMK()
        let password = "my strong recovery phrase 2026!"
        let pack = try createRecoveryPack(mk: mk, password: password, iterations: 1000)
        XCTAssertLessThan(pack.count, 4096)
        let restored = try openRecoveryPack(pack, password: password)
        XCTAssertEqual(keyData(restored), keyData(mk))
        XCTAssertThrowsError(try openRecoveryPack(pack, password: "wrong password"))
    }

    func testTamperedRecoveryPackFails() throws {
        let pack = try createRecoveryPack(mk: generateMK(), password: "pw", iterations: 1000)
        var tampered = pack
        tampered[tampered.count - 5] ^= 0x01
        XCTAssertThrowsError(try openRecoveryPack(tampered, password: "pw"))
    }
}
