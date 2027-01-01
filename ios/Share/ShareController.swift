import UIKit
import UniformTypeIdentifiers

final class ShareController: UIViewController {
  private let status = UILabel()
  private let save = UIButton(type: .system)
  private let cancel = UIButton(type: .system)
  private var photos: [NSItemProvider] = []
  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    photos = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap {
      $0.attachments ?? []
    }.filter { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }
    let image = UIImageView(
      image: UIImage(
        systemName: "lock.shield", withConfiguration: UIImage.SymbolConfiguration(pointSize: 44)))
    image.contentMode = .scaleAspectFit
    let title = UILabel()
    title.font = .preferredFont(forTextStyle: .title2)
    title.text = "Save to Jharokha"
    status.numberOfLines = 0
    status.textAlignment = .center
    status.textColor = .secondaryLabel
    status.text =
      "Save \(photos.count) photos to your encrypted inbox. Open Jharokha to choose a frame."
    save.configuration = .filled()
    save.setTitle("Save Privately", for: .normal)
    save.addTarget(self, action: #selector(store), for: .touchUpInside)
    cancel.setTitle("Cancel", for: .normal)
    cancel.addTarget(self, action: #selector(done), for: .touchUpInside)
    let stack = UIStackView(arrangedSubviews: [image, title, status, save, cancel])
    stack.axis = .vertical
    stack.alignment = .center
    stack.spacing = 20
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
      stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
      stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28),
    ])
    if photos.isEmpty || photos.count > 50
      || (try? Inbox.directory().appendingPathComponent("recipient").checkResourceIsReachable())
        != true
    {
      save.isEnabled = false
      status.text = "Sign in to Jharokha on this phone first, then share up to 50 photos."
    }
  }
  @objc func done() { extensionContext?.completeRequest(returningItems: nil) }
  @objc func store() {
    save.isEnabled = false
    cancel.isEnabled = false
    Task {
      var count = 0
      for p in photos {
        do {
          let data: Data = try await withCheckedThrowingContinuation { continuation in
            p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
              if let data {
                continuation.resume(returning: data)
              } else {
                continuation.resume(throwing: Problem.issue("Image unavailable"))
              }
            }
          }
          try Inbox.put(Inbox.render(data))
          count += 1
        } catch { continue }
      }
      status.text = "Saved \(count) of \(photos.count) photos privately."
      cancel.isEnabled = true
      cancel.setTitle("Done", for: .normal)
    }
  }
}
