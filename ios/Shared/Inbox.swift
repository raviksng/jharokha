import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum Problem: LocalizedError {
  case issue(String)
  var errorDescription: String? {
    if case .issue(let s) = self { return s }
    return nil
  }
}
enum Inbox {
  static func directory() throws -> URL {
    guard let id = Bundle.main.object(forInfoDictionaryKey: "GroupID") as? String,
      var root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    else { throw Problem.issue("Set up the shared app group in Xcode.") }
    root.appendPathComponent("Inbox", isDirectory: true)
    try FileManager.default.createDirectory(
      at: root, withIntermediateDirectories: true,
      attributes: [.protectionKey: FileProtectionType.complete])
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try root.setResourceValues(values)
    return root
  }
  static func render(_ data: Data, size: Int = 1800) throws -> Data {
    guard data.count <= 80_000_000, let src = CGImageSourceCreateWithData(data as CFData, nil),
      let im = CGImageSourceCreateThumbnailAtIndex(
        src, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: size,
        ] as CFDictionary)
    else { throw Problem.issue("This photo could not be read.") }
    let buffer = NSMutableData()
    guard
      let dest = CGImageDestinationCreateWithData(
        buffer, UTType.jpeg.identifier as CFString, 1, nil)
    else { throw Problem.issue("Couldn’t create a preview.") }
    CGImageDestinationAddImage(
      dest, im, [kCGImageDestinationLossyCompressionQuality: 0.89] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { throw Problem.issue("Couldn’t finish the copy.") }
    return buffer as Data
  }
  static func key(_ secret: SharedSecret) -> SymmetricKey {
    secret.hkdfDerivedSymmetricKey(
      using: SHA256.self, salt: Data("Jharokha inbox v1".utf8), sharedInfo: Data(),
      outputByteCount: 32)
  }
  static func put(_ data: Data) throws {
    let folder = try directory()
    let recipient = try Curve25519.KeyAgreement.PublicKey(
      rawRepresentation: Data(contentsOf: folder.appendingPathComponent("recipient")))
    let ephemeral = Curve25519.KeyAgreement.PrivateKey()
    let k = try key(ephemeral.sharedSecretFromKeyAgreement(with: recipient))
    guard let box = try AES.GCM.seal(data, using: k).combined else {
      throw Problem.issue("Encryption failed.")
    }
    try (ephemeral.publicKey.rawRepresentation + box).write(
      to: folder.appendingPathComponent(UUID().uuidString + ".sealed"),
      options: [.atomic, .completeFileProtection])
  }
  static func read(_ file: URL, with identity: Curve25519.KeyAgreement.PrivateKey) throws -> Data {
    let bytes = try Data(contentsOf: file)
    let peer = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: bytes.prefix(32))
    let k = try key(identity.sharedSecretFromKeyAgreement(with: peer))
    return try AES.GCM.open(AES.GCM.SealedBox(combined: bytes.dropFirst(32)), using: k)
  }
}
