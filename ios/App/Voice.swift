import AVFoundation
import Speech
import SwiftUI

@MainActor final class Voice: ObservableObject {
  @Published var recording = false
  private let engine = AVAudioEngine()
  private var task: SFSpeechRecognitionTask?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var ticket = UUID()
  func stop() {
    ticket = UUID()
    task?.cancel()
    task = nil
    request?.endAudio()
    request = nil
    if recording {
      engine.stop()
      engine.inputNode.removeTap(onBus: 0)
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    recording = false
  }
  func start(_ update: @escaping (String) -> Void) async throws {
    stop()
    let id = ticket
    guard let recognizer = SFSpeechRecognizer(locale: Locale.current), recognizer.isAvailable,
      recognizer.supportsOnDeviceRecognition
    else {
      throw Problem.issue(
        "On-device speech is unavailable for this language. Type your request instead.")
    }
    let permission = await withCheckedContinuation { c in
      SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
    }
    guard permission == .authorized, await AVAudioApplication.requestRecordPermission() else {
      throw Problem.issue(
        "Enable Speech Recognition and Microphone in Settings, or type a request.")
    }
    guard ticket == id, UIApplication.shared.applicationState == .active else { return }
    let audio = AVAudioSession.sharedInstance()
    try audio.setCategory(.record, mode: .measurement)
    try audio.setActive(true)
    let req = SFSpeechAudioBufferRecognitionRequest()
    req.requiresOnDeviceRecognition = true
    req.shouldReportPartialResults = true
    request = req
    let input = engine.inputNode
    let format = input.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else {
      throw Problem.issue("Microphone unavailable.")
    }
    input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in req.append(buffer) }
    recording = true
    do { try engine.start() } catch {
      stop()
      throw error
    }
    task = recognizer.recognitionTask(with: req) { [weak self] result, error in
      Task { @MainActor in
        guard let self, self.ticket == id else { return }
        if let result { update(result.bestTranscription.formattedString) }
        if error != nil || result?.isFinal == true { self.stop() }
      }
    }
    Task {
      try? await Task.sleep(for: .seconds(30))
      if ticket == id { stop() }
    }
  }
}
