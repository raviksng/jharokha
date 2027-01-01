import AppIntents

struct SearchPhotosIntent: AppIntent {
  static var title: LocalizedStringResource = "Find photos in Jharokha"
  static var description = IntentDescription(
    "Open your private library to speak or type a photo request.")
  static var openAppWhenRun: Bool = true
  static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
  func perform() async throws -> some IntentResult { .result() }
}
struct JharokhaShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: SearchPhotosIntent(),
      phrases: ["Find photos in \(.applicationName)", "Search \(.applicationName)"],
      shortTitle: "Find Photos", systemImageName: "photo.on.rectangle")
  }
}
