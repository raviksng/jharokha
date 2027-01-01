import CryptoKit
import XCTest

@testable import Jharokha

final class PrivateTests: XCTestCase {
  func testRoomRules() {
    var p = Shot(id: "fixture", words: [])
    XCTAssertFalse(p.coversLiving || p.coversBedroom)
    p.route = .bedroom
    XCTAssertFalse(p.coversLiving)
    XCTAssertTrue(p.coversBedroom)
    p.route = .both
    XCTAssertFalse(p.coversLiving || p.coversBedroom)
    p.safe = true
    XCTAssertTrue(p.coversLiving && p.coversBedroom)
    p.route = Route.none
    XCTAssertFalse(p.coversLiving || p.coversBedroom)
  }
  func testInboxTamperAndWrongRecipient() throws {
    let recipient = Curve25519.KeyAgreement.PrivateKey()
    let sender = Curve25519.KeyAgreement.PrivateKey()
    let key = try Inbox.key(sender.sharedSecretFromKeyAgreement(with: recipient.publicKey))
    let payload = Data("private test fixture".utf8)
    var bytes =
      try sender.publicKey.rawRepresentation + XCTUnwrap(AES.GCM.seal(payload, using: key).combined)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try bytes.write(to: url)
    XCTAssertEqual(try Inbox.read(url, with: recipient), payload)
    XCTAssertThrowsError(try Inbox.read(url, with: Curve25519.KeyAgreement.PrivateKey()))
    bytes[bytes.count - 1] ^= 1
    try bytes.write(to: url)
    XCTAssertThrowsError(try Inbox.read(url, with: recipient))
  }
  @MainActor func testLockAndSearch() async throws {
    let library = Library()
    library.demo = true
    library.open = true
    library.data.shots = [
      Shot(
        id: "fixture", date: ISO8601DateFormatter().date(from: "2024-10-01T12:00:00Z"),
        words: ["beach"]), Shot(id: "undated", words: ["beach"]),
    ]
    library.query = "20 beach photos from fall 2024"
    library.search()
    XCTAssertEqual(library.draft, ["fixture"])
    library.choose("fixture", .bedroom)
    XCTAssertFalse(library.data.shots[0].coversLiving)
    library.lock()
    XCTAssertFalse(library.open)
    XCTAssertTrue(library.data.shots.isEmpty && library.query.isEmpty && library.draft.isEmpty)
  }
}
