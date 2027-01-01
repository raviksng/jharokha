import CryptoKit
import LocalAuthentication
import Security
import SwiftUI
import Vision

enum Route: String, Codable, CaseIterable, Identifiable {
  case living = "Living room"
  case bedroom = "Bedroom"
  case both = "Both frames"
  case none = "None"
  var id: String { rawValue }
  var symbol: String {
    switch self {
    case .living: "sofa"
    case .bedroom: "bed.double"
    case .both: "rectangle.on.rectangle"
    case .none: "nosign"
    }
  }
}
struct Shot: Identifiable, Codable {
  let id: String
  var date: Date?
  var words: [String]
  var names: String = ""
  var route: Route?
  var safe = false
  var reviewed = false
  var coversLiving: Bool { safe && (route == .living || route == .both) }
  var coversBedroom: Bool { route == .bedroom || (route == .both && safe) }
}
struct Album: Identifiable, Codable {
  var id = UUID()
  var title: String
  var ids: [String]
}
struct CollectionData: Codable {
  var shots: [Shot] = []
  var albums: [Album] = []
  var remote: [String: String] = [:]
  var sent: Set<String> = []
  var pickerID: String?
}
struct CryptoStore {
  let root: URL
  let key: SymmetricKey
  let owner: String
  init(sub: String) throws {
    owner = sub
    let account = SHA256.hash(data: Data(sub.utf8)).map { String(format: "%02x", $0) }.joined()
    var folder = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
    ).appendingPathComponent(account, isDirectory: true)
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true,
      attributes: [.protectionKey: FileProtectionType.complete])
    var flags = URLResourceValues()
    flags.isExcludedFromBackup = true
    try folder.setResourceValues(flags)
    root = folder
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "Jharokha.personal.v1", kSecAttrAccount as String: "owner",
      kSecReturnData as String: true,
    ]
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecSuccess, let bytes = result as? Data, bytes.count == 64 {
      guard bytes.prefix(32) == Data(SHA256.hash(data: Data(sub.utf8))) else {
        throw Problem.issue("Use the Google account that set up this iPhone.")
      }
      key = SymmetricKey(data: bytes.suffix(32))
    } else if status == errSecItemNotFound
      && !FileManager.default.fileExists(atPath: folder.appendingPathComponent("catalog").path)
    {
      let newKey = SymmetricKey(size: .bits256)
      query.removeValue(forKey: kSecReturnData as String)
      query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
      query[kSecValueData as String] =
        Data(SHA256.hash(data: Data(sub.utf8))) + newKey.withUnsafeBytes { Data($0) }
      guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else {
        throw Problem.issue("A device passcode is required for this private library.")
      }
      key = newKey
    } else {
      throw Problem.issue("The device key is unavailable. Your library stays locked.")
    }
  }
  func read(_ name: String) throws -> Data {
    let box = try AES.GCM.SealedBox(combined: Data(contentsOf: root.appendingPathComponent(name)))
    return try AES.GCM.open(box, using: key, authenticating: Data(name.utf8))
  }
  func write(_ bytes: Data, _ name: String) throws {
    guard let blob = try AES.GCM.seal(bytes, using: key, authenticating: Data(name.utf8)).combined
    else { throw Problem.issue("Encryption failed.") }
    try blob.write(
      to: root.appendingPathComponent(name), options: [.atomic, .completeFileProtection])
  }
  func identity() throws -> Curve25519.KeyAgreement.PrivateKey {
    if !FileManager.default.fileExists(atPath: root.appendingPathComponent("inbox-key").path) {
      try write(Curve25519.KeyAgreement.PrivateKey().rawRepresentation, "inbox-key")
    }
    return try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: read("inbox-key"))
  }
}
@MainActor final class Library: ObservableObject {
  @Published var data = CollectionData()
  @Published var open = false
  @Published var working = false
  @Published var message = ""
  @Published var query = ""
  @Published var demo = false
  @Published var draft: [String] = []
  @Published var showDraft = false
  var store: CryptoStore?
  var last: [Shot]?
  var generation = UUID()
  var unlockInProgress = false
  func run(_ block: @escaping @MainActor () async throws -> Void) {
    guard !working else { return }
    working = true
    Task {
      defer { working = false }
      do { try await block() } catch let problem as Problem {
        message = problem.localizedDescription
      } catch { message = "Couldn’t complete the request. Check access and try again." }
    }
  }
  func authenticate() async throws {
    let context = LAContext()
    guard
      try await context.evaluatePolicy(
        .deviceOwnerAuthentication, localizedReason: "Unlock your private photo library")
    else { throw Problem.issue("Unlock cancelled.") }
  }
  func signIn() async throws {
    let user = try await Google.shared.login()
    guard let allowed = Bundle.main.object(forInfoDictionaryKey: "OwnerEmail") as? String,
      allowed.lowercased() == user.email.lowercased()
    else { throw Problem.issue("This Google address is not the configured owner.") }
    try await authenticate()
    guard UIApplication.shared.applicationState == .active else {
      throw Problem.issue("Return to Jharokha and unlock again.")
    }
    let vault = try CryptoStore(sub: user.sub)
    let catalog = vault.root.appendingPathComponent("catalog")
    let loaded =
      FileManager.default.fileExists(atPath: catalog.path)
      ? try JSONDecoder().decode(CollectionData.self, from: vault.read("catalog"))
      : CollectionData()
    let key = try vault.identity()
    let inbox = try Inbox.directory()
    try key.publicKey.rawRepresentation.write(
      to: inbox.appendingPathComponent("recipient"), options: [.atomic, .completeFileProtection])
    store = vault
    data = loaded
    open = true
    try await importInbox()
  }
  func importInbox() async throws {
    guard let vault = store else { return }
    let key = try vault.identity()
    let files = try FileManager.default.contentsOfDirectory(
      at: Inbox.directory(), includingPropertiesForKeys: nil
    ).filter { $0.pathExtension == "sealed" }
    for file in files {
      guard open else { return }
      try await add(Inbox.read(file, with: key))
      if open { try FileManager.default.removeItem(at: file) }
    }
  }
  func lock() {
    generation = UUID()
    open = false
    demo = false
    store = nil
    data = CollectionData()
    last = nil
    query = ""
    draft = []
    showDraft = false
    message = ""
  }
  func commit(_ next: CollectionData) throws {
    if let store {
      try store.write(JSONEncoder().encode(next), "catalog")
    } else if !demo {
      throw Problem.issue("Unlock your library first.")
    }
    data = next
  }
  func edit(_ body: (inout CollectionData) -> Void) {
    var next = data
    body(&next)
    do { try commit(next) } catch { message = "Couldn’t save this change." }
  }
  func image(_ id: String, full: Bool = false) -> UIImage? {
    if demo { return UIImage(systemName: id) }
    guard let bytes = try? store?.read(id + (full ? ".photo" : ".thumb")) else { return nil }
    return UIImage(data: bytes)
  }
  func add(_ raw: Data, _ date: Date? = nil) async throws {
    guard store != nil else { throw Problem.issue("Library locked.") }
    let ticket = generation
    let (photo, thumb, words, stamp) = try await Task.detached(priority: .userInitiated) {
      () -> (Data, Data, [String], Date?) in
      let photo = try Inbox.render(raw)
      let thumb = try Inbox.render(photo, size: 420)
      var stamp = date
      if stamp == nil, let source = CGImageSourceCreateWithData(raw as CFData, nil),
        let meta = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
        let exif = meta[kCGImagePropertyExifDictionary] as? [CFString: Any],
        let value = exif[kCGImagePropertyExifDateTimeOriginal] as? String
      {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        stamp = f.date(from: value)
      }
      let classifier = VNClassifyImageRequest()
      try? VNImageRequestHandler(data: thumb).perform([classifier])
      let tags = (classifier.results ?? []).filter { $0.confidence > 0.12 }.prefix(12).map {
        $0.identifier.replacingOccurrences(of: "_", with: " ")
      }
      return (photo, thumb, tags, stamp)
    }.value
    guard let store, open, generation == ticket else { throw Problem.issue("Library locked.") }
    let id = SHA256.hash(data: photo).map { String(format: "%02x", $0) }.joined()
    guard !data.shots.contains(where: { $0.id == id }) else { return }
    try store.write(photo, id + ".photo")
    try store.write(thumb, id + ".thumb")
    var next = data
    next.shots.insert(Shot(id: id, date: stamp, words: words), at: 0)
    try commit(next)
  }
  func pickGoogle() async throws {
    let ticket = generation
    let account = try await Google.shared.login(scope: Google.pickerScope)
    guard account.sub == store?.owner, ticket == generation else {
      throw Problem.issue("Select the Google account used to sign in.")
    }
    if let id = data.pickerID {
      try await Google.shared.receive(id, account) { [weak self] bytes, date in
        guard let self, self.open, self.generation == ticket else {
          throw Problem.issue("Library locked.")
        }
        try await self.add(bytes, date)
      }
      if generation == ticket { edit { $0.pickerID = nil } }
    } else {
      let (id, url) = try await Google.shared.begin(account)
      guard generation == ticket else { return }
      var next = data
      next.pickerID = id
      try commit(next)
      guard await UIApplication.shared.open(url) else {
        throw Problem.issue("Google Photos couldn’t open. Cancel the selection and try again.")
      }
    }
  }
  func choose(_ id: String, _ route: Route) {
    guard let i = data.shots.firstIndex(where: { $0.id == id }) else { return }
    last = data.shots
    edit {
      $0.shots[i].route = route
      $0.shots[i].safe = route == .both || route == .living
      $0.shots[i].reviewed = true
    }
  }
  func search() {
    let terms = query.lowercased().replacingOccurrences(of: "of202", with: "of 202").split {
      !$0.isLetter && !$0.isNumber
    }.map(String.init)
    let numbers = terms.compactMap { Int($0) }
    let year = numbers.first { $0 >= 1900 && $0 <= 2100 }
    let count = numbers.first { $0 > 0 && $0 < 1000 } ?? 20
    let seasons = [
      "fall": [9, 10, 11], "autumn": [9, 10, 11], "winter": [12, 1, 2], "spring": [3, 4, 5],
      "summer": [6, 7, 8],
    ]
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    let months = f.monthSymbols.map { $0.lowercased() }
    let selected =
      terms.compactMap { seasons[$0] }.first
      ?? terms.compactMap { t in months.firstIndex(of: t).map { $0 + 1 } }
    let stop = Set(
      "show find give create album make top best the a an of from with on in where looking look for photos pictures shots and please my i"
        .split(separator: " ").map(String.init))
    let words = terms.map { $0 == "i" ? "me" : $0 }.filter {
      Int($0) == nil && !stop.contains($0) && seasons[$0] == nil && !months.contains($0)
    }
    let filtered = data.shots.filter { shot in
      if year != nil || !selected.isEmpty {
        guard let date = shot.date else { return false }
        let m = Calendar.current.component(.month, from: date)
        let y =
          Calendar.current.component(.year, from: date)
          - (terms.contains("winter") && m <= 2 ? 1 : 0)
        if let year, year != y { return false }
        if !selected.isEmpty && !selected.contains(m) { return false }
      }
      let haystack = Set(
        (shot.names + " " + shot.words.joined(separator: " ")).lowercased().split { !$0.isLetter }
          .map(String.init))
      return words.allSatisfy { haystack.contains($0) }
    }
    draft = filtered.prefix(count).map { $0.id }
    showDraft = true
  }
}
