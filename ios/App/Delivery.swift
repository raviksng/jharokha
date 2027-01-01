import AVKit
import CryptoKit
import MessageUI
import SwiftUI

struct ShareItems: UIViewControllerRepresentable {
  let images: [URL]
  func makeUIViewController(context: Context) -> UIActivityViewController {
    let vc = UIActivityViewController(activityItems: images, applicationActivities: nil)
    vc.excludedActivityTypes = [
      .addToReadingList, .assignToContact, .copyToPasteboard, .mail, .message, .postToFacebook,
      .postToTwitter, .saveToCameraRoll, .airDrop, .print,
    ]
    return vc
  }
  func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
struct FrameMail: UIViewControllerRepresentable {
  let photo: Data
  let address: String
  func makeCoordinator() -> Delegate { Delegate() }
  class Delegate: NSObject, MFMailComposeViewControllerDelegate {
    func mailComposeController(
      _ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult,
      error: Error?
    ) { controller.dismiss(animated: true) }
  }
  func makeUIViewController(context: Context) -> MFMailComposeViewController {
    let mail = MFMailComposeViewController()
    mail.mailComposeDelegate = context.coordinator
    mail.setToRecipients([address])
    mail.setSubject("Jharokha")
    mail.addAttachmentData(photo, mimeType: "image/jpeg", fileName: "Photo.jpg")
    return mail
  }
  func updateUIViewController(_ vc: MFMailComposeViewController, context: Context) {}
}
enum Slideshow {
  static func movie(_ files: [URL], _ target: URL) async throws {
    let writer = try AVAssetWriter(outputURL: target, fileType: .mp4)
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 1920, AVVideoHeightKey: 1080,
      ])
    let adapter = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: 1920, kCVPixelBufferHeightKey as String: 1080,
        kCVPixelBufferCGImageCompatibilityKey as String: true,
        kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
      ])
    let error = Problem.issue("Couldn’t prepare this slideshow.")
    guard writer.canAdd(input) else { throw error }
    writer.add(input)
    guard writer.startWriting() else { throw error }
    writer.startSession(atSourceTime: .zero)
    for (i, file) in files.enumerated() {
      while !input.isReadyForMoreMediaData {
        guard writer.status == .writing else { throw error }
        try await Task.sleep(for: .milliseconds(25))
      }
      try autoreleasepool {
        guard let pool = adapter.pixelBufferPool,
          let src = CGImageSourceCreateWithURL(file as CFURL, nil),
          let im = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { throw error }
        var pixel: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixel)
        guard let pixel else { throw error }
        CVPixelBufferLockBaseAddress(pixel, [])
        defer { CVPixelBufferUnlockBaseAddress(pixel, []) }
        guard
          let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(pixel), width: 1920, height: 1080,
            bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixel),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue
              | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { throw error }
        let scale = min(1920 / CGFloat(im.width), 1080 / CGFloat(im.height))
        let w = CGFloat(im.width) * scale
        let h = CGFloat(im.height) * scale
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 1920, height: 1080))
        ctx.draw(im, in: CGRect(x: (1920 - w) / 2, y: (1080 - h) / 2, width: w, height: h))
        guard
          adapter.append(
            pixel, withPresentationTime: CMTime(seconds: Double(i * 6), preferredTimescale: 600))
        else { throw error }
      }
    }
    writer.endSession(
      atSourceTime: CMTime(seconds: Double(files.count * 6), preferredTimescale: 600))
    input.markAsFinished()
    await writer.finishWriting()
    guard writer.status == .completed else { throw error }
  }
}
struct AirButton: UIViewRepresentable {
  func makeUIView(context: Context) -> AVRoutePickerView {
    let picker = AVRoutePickerView()
    picker.prioritizesVideoDevices = true
    return picker
  }
  func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
struct Delivery: View {
  @EnvironmentObject var lib: Library
  @State private var destination = 0
  @State private var frameAddress = ""
  @State private var path: [URL] = []
  @State private var player: AVPlayer?
  @State private var mail: Data?
  @State private var confirm = ""
  @State private var coapproved = false
  @State private var sharing = false
  @State private var mailing = false
  @State private var account: Google.Account?
  @State private var note = ""
  @State private var selection: [Shot] = []
  var room: String { ["Living room", "Bedroom", "TV"][destination] }
  var chosen: [Shot] {
    lib.data.shots.filter {
      destination == 0
        ? $0.coversLiving : destination == 1 ? $0.coversBedroom : $0.safe && $0.route != Route.none
    }
  }
  var shared: [Shot] { chosen.filter { $0.safe } }
  static var exports: URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(
      "JharokhaDelivery", isDirectory: true)
  }
  static func clean() { try? FileManager.default.removeItem(at: exports) }
  func prepare(_ mode: String) {
    selection = (mode == "Aura" ? chosen : shared)
    guard !selection.isEmpty else { return }
    confirm = mode
  }
  func send(_ mode: String) async throws {
    guard let store = lib.store, !lib.demo else { return }
    let ticket = lib.generation
    let roomLabel = room
    let shots = selection
    let valid = mode == "Aura" ? chosen : shared
    guard !shots.isEmpty, shots.map(\.id) == valid.map(\.id),
      shots.allSatisfy({ $0.safe || (mode == "Aura" && destination == 1 && coapproved) })
    else { throw Problem.issue("Review the selection again.") }
    try await lib.authenticate()
    guard lib.generation == ticket else { return }
    if mode == "Google" {
      let auth = try await Google.shared.login(scope: Google.framesScope)
      guard auth.sub != store.owner, lib.generation == ticket else {
        throw Problem.issue("Choose the separate Google account for your frames.")
      }
      account = auth
      return
    }
    if mode == "Mail" {
      guard MFMailComposeViewController.canSendMail(), shots.count == 1,
        frameAddress.range(
          of: #"^[a-zA-Z0-9._+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$"#, options: .regularExpression)
          != nil
      else {
        throw Problem.issue("Configure Apple Mail and enter the frame’s unique email address.")
      }
      mail = try store.read(shots[0].id + ".photo")
      mailing = true
      return
    }
    Self.clean()
    let dir = Self.exports
    try FileManager.default.createDirectory(
      at: dir, withIntermediateDirectories: true,
      attributes: [.protectionKey: FileProtectionType.complete])
    var files: [URL] = []
    for (i, shot) in shots.enumerated() {
      let file = dir.appendingPathComponent("\(i+1).jpg")
      try store.read(shot.id + ".photo").write(
        to: file, options: [.atomic, .completeFileProtection])
      files.append(file)
    }
    if mode == "TV" {
      let url = dir.appendingPathComponent("Slideshow.mp4")
      try await Slideshow.movie(files, url)
      guard lib.generation == ticket else {
        Self.clean()
        return
      }
      let p = AVPlayer(url: url)
      p.allowsExternalPlayback = true
      player = p
    } else {
      path = files
      sharing = true
    }
    note = "Prepared \(shots.count) for \(roomLabel)."
  }
  func publish(_ auth: Google.Account) async throws {
    let ticket = lib.generation
    let slot = auth.sub + "-" + room
    let title = "Jharokha · " + room
    var album = lib.data.remote[slot]
    if album == nil {
      let created = try await Google.shared.createAlbum(title, auth)
      guard ticket == lib.generation else { return }
      var next = lib.data
      next.remote[slot] = created
      try lib.commit(next)
      album = created
    }
    guard let album else { return }
    var count = 0
    for shot in selection {
      guard lib.generation == ticket, let store = lib.store,
        shared.contains(where: { $0.id == shot.id }), shot.safe
      else { return }
      let marker = album + "-" + shot.id
      if lib.data.sent.contains(marker) { continue }
      try await Google.shared.upload(store.read(shot.id + ".photo"), to: album, account: auth)
      guard lib.generation == ticket else { return }
      var next = lib.data
      next.sent.insert(marker)
      try lib.commit(next)
      count += 1
    }
    note =
      "Added \(count) new photos to \(title). Enable Auto-Add for that album in Aura. Frame delivery isn’t verified."
  }
  var body: some View {
    NavigationStack {
      List {
        Picker("Destination", selection: $destination) {
          Text("Living room").tag(0)
          Text("Bedroom").tag(1)
          Text("TV").tag(2)
        }.pickerStyle(.segmented)
        Section {
          ScrollView(.horizontal) {
            HStack {
              ForEach(chosen) { s in
                Thumb(shot: s).frame(width: 86, height: 96).clipShape(
                  RoundedRectangle(cornerRadius: 10))
              }
            }
          }
          Text("\(chosen.count) selected · \(shared.count) guest-safe")
        } footer: {
          Text(
            "Only photos you approved for guests can go to Google, email or TV. None clears a pending choice only."
          )
        }
        if lib.demo {
          Text("Sample library. Delivery is disabled.")
        } else if destination == 2 {
          Button("Prepare AirPlay slideshow", systemImage: "airplayvideo") { prepare("TV") }
            .disabled(shared.isEmpty)
          if let player {
            VideoPlayer(player: player).frame(height: 230)
            HStack {
              Text("Choose your TV, then play")
              Spacer()
              AirButton().frame(width: 48, height: 48)
            }
          }
        } else {
          Section("Google Photos Auto-Add") {
            Button("Connect frames account", systemImage: "photo.on.rectangle.angled") {
              prepare("Google")
            }.disabled(shared.isEmpty)
            if let account {
              Text(account.email)
              Button("Add \(selection.count) to \(room)") {
                self.account = nil
                lib.run { try await publish(account) }
              }
            }
            Text(
              "In Aura, link only the matching room’s album. Adding here does not remove earlier uploads."
            ).font(.footnote)
          }
          Section("Direct Aura upload") {
            if chosen.count > shared.count {
              Toggle("Both owners reviewed the private photos", isOn: $coapproved)
            }
            Button("Open Share Sheet", systemImage: "square.and.arrow.up") { prepare("Aura") }
              .disabled(chosen.isEmpty || (chosen.count > shared.count && !coapproved))
            Text(
              "Select Aura, then confirm the correct frame. Other share destinations may be visible."
            ).font(.footnote)
          }
          Section("Email one shared photo") {
            TextField("Frame email from Aura", text: $frameAddress).textInputAutocapitalization(
              .never
            ).keyboardType(.emailAddress).autocorrectionDisabled()
            Button("Compose in Mail") { prepare("Mail") }.disabled(
              shared.count != 1 || frameAddress.isEmpty)
            Text(
              "Select one guest-safe photo. Send from your Aura member address. A copy stays in Sent."
            ).font(.footnote)
          }
        }
        if !note.isEmpty { Text(note) }
      }.navigationTitle("Review").disabled(lib.working)
        .onChange(of: destination) {
          account = nil
          coapproved = false
          player?.pause()
          player = nil
          note = ""
          frameAddress = ""
        }
        .onChange(of: lib.data.shots.map { $0.route }) {
          account = nil
          coapproved = false
          player?.pause()
          player = nil
        }
        .onDisappear {
          player?.pause()
          player = nil
          account = nil
        }
        .confirmationDialog(
          "Review \(selection.count) photos for \(room)",
          isPresented: Binding(get: { !confirm.isEmpty }, set: { if !$0 { confirm = "" } }),
          titleVisibility: .visible
        ) {
          let mode = confirm
          Button(mode == "Google" ? "Choose frames account" : "Continue to \(mode)") {
            lib.run { try await send(mode) }
          }
          Button("Cancel", role: .cancel) {}
        }
        .sheet(
          isPresented: $sharing,
          onDismiss: {
            Self.clean()
            path = []
          }
        ) { ShareItems(images: path) }
        .sheet(isPresented: $mailing, onDismiss: { mail = nil }) {
          if let mail { FrameMail(photo: mail, address: frameAddress) }
        }
    }
  }
}
