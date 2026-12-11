// ⚠️ 未在本机编译，将由 GitHub Actions 的 macOS runner 真编译真执行
// 对齐 packages/core/test/object.test.ts 的 6 个用例

import XCTest
@testable import PhotoVaultCore

final class ObjectModelTests: XCTestCase {

    func testSha256HexStableAnd64Chars() {
        let a = sha256Hex("hello".data(using: .utf8)!)
        let b = sha256Hex("hello".data(using: .utf8)!)
        let c = sha256Hex("world".data(using: .utf8)!)
        XCTAssertEqual(a.count, 64)
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
        XCTAssertTrue(a.allSatisfy { $0.isHexDigit })
    }

    func testRemoteKeyContentAddressedAndParsable() {
        let hash = sha256Hex("photo-001".data(using: .utf8)!)
        let key = makeRemoteKey(hash: hash, mime: "image/heic")
        XCTAssertTrue(key.hasPrefix("media/\(hash.prefix(2))/\(hash)."))
        XCTAssertTrue(key.hasSuffix(".heic"))
        XCTAssertTrue(isSafeRemoteKey(key))
    }

    func testUnknownMimeFallsBackToBin() {
        let hash = sha256Hex("x".data(using: .utf8)!)
        XCTAssertTrue(makeRemoteKey(hash: hash, mime: "application/x-weird").hasSuffix(".bin"))
    }

    func testUnsafeRemoteKeysRejected() {
        XCTAssertFalse(isSafeRemoteKey("media/../secret.txt"))
        XCTAssertFalse(isSafeRemoteKey("media//double.heic"))
        XCTAssertFalse(isSafeRemoteKey("/absolute/path"))
        XCTAssertFalse(isSafeRemoteKey("media/aa/\(String(repeating: "a", count: 64)).exe\\evil"))
    }

    func testAssetLifecycleImmutableUpdates() {
        let hash = sha256Hex("media".data(using: .utf8)!)
        let rec = createAssetRecord(phAssetId: "PH_1", filename: "IMG_0001.HEIC",
                                    mime: "image/heic", size: 1024, contentHash: hash)
        XCTAssertTrue(rec.localPresent)
        XCTAssertNil(rec.uploadedAt)

        let uploaded = markUploaded(rec: rec, meta: UploadedMeta(
            remoteKey: makeRemoteKey(hash: hash, mime: "image/heic"),
            etag: "etag-1", versionId: "v1", encryptedSize: 1100))
        XCTAssertNotNil(uploaded.uploadedAt)
        XCTAssertEqual(uploaded.etag, "etag-1")

        let removed = markLocalRemoved(rec: uploaded)
        XCTAssertFalse(removed.localPresent)
        XCTAssertTrue(uploaded.localPresent, "原对象不应被修改")
    }

    func testDeduplicationSameContentSameKey() {
        let hash = sha256Hex("duplicate".data(using: .utf8)!)
        XCTAssertEqual(makeRemoteKey(hash: hash, mime: "image/jpeg"),
                       makeRemoteKey(hash: hash, mime: "image/jpeg"))
    }
}

private extension Character {
    var isHexDigit: Bool { self.isNumber || ("a"..."f").contains(self) }
}
