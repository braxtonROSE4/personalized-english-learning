import AVFoundation
import Speech
import SwiftUI

@MainActor final class VoiceNote: NSObject, ObservableObject, AVAudioRecorderDelegate {
  @Published var recording = false
  @Published var working = false
  @Published var clip: Data?
  @Published var transcript = ""
  @Published var message = ""
  var recorder: AVAudioRecorder?
  var player: AVAudioPlayer?
  var recognition: SFSpeechRecognitionTask?
  private var token = UUID()
  private let session = AVAudioSession.sharedInstance()
  static let directory = URL.temporaryDirectory.appendingPathComponent(
    "EnglishAnswer", isDirectory: true)
  static func clearOrphans() { try? FileManager.default.removeItem(at: directory) }
  func reset(keepTranscript: Bool = false) {
    token = UUID()
    recognition?.cancel()
    recognition = nil
    recorder?.stop()
    recorder = nil
    player?.stop()
    player = nil
    if recording || working { deactivate() }
    recording = false
    working = false
    clip = nil
    if !keepTranscript { transcript = "" }
    message = ""
    Self.clearOrphans()
  }
  func deactivate() {
    try? session.setActive(false, options: .notifyOthersOnDeactivation)
    try? session.setCategory(.playback, mode: .default)
  }
  func play() {
    guard let clip else { return }
    player?.stop()
    do {
      try session.setCategory(.playback, mode: .default)
      player = try AVAudioPlayer(data: clip)
      if player?.play() != true { throw Tutor.invalid }
    } catch { message = tr("Couldn’t play. Try recording again.", "无法播放，请重录。") }
  }
  func start() {
    reset()
    working = true
    let active = token
    Task {
      #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-deny-course-mic") {
          denied()
          return
        }
      #endif
      let allowed = await AVAudioApplication.requestRecordPermission()
      guard token == active else { return }
      guard allowed else {
        denied()
        return
      }
      do {
        try FileManager.default.createDirectory(
          at: Self.directory, withIntermediateDirectories: true)
        let url = Self.directory.appendingPathComponent(UUID().uuidString + ".m4a")
        try session.setCategory(.playAndRecord, mode: .default, options: .defaultToSpeaker)
        try session.setActive(true)
        let r = try AVAudioRecorder(
          url: url,
          settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
          ])
        r.delegate = self
        guard r.record(forDuration: 45) else { throw Tutor.invalid }
        recorder = r
        recording = true
        working = false
      } catch {
        reset()
        denied()
      }
    }
  }
  func denied() {
    working = false
    message = tr(
      "Microphone unavailable. Type below or allow access in iOS Settings.", "麦克风不可用，可打字或在系统设置中授权。")
  }
  nonisolated func audioRecorderDidFinishRecording(
    _ recorder: AVAudioRecorder, successfully flag: Bool
  ) {
    Task { @MainActor in if self.recorder === recorder { self.finish() } }
  }
  func finish() {
    guard let recorder, recording else { return }
    recording = false
    working = true
    self.recorder = nil
    recorder.stop()
    deactivate()
    let url = recorder.url
    clip = try? Data(contentsOf: url)
    let active = token
    Task {
      guard clip != nil, let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
        recognizer.supportsOnDeviceRecognition
      else {
        unavailable()
        return
      }
      let allowed = await withCheckedContinuation { continuation in
        SFSpeechRecognizer.requestAuthorization { value in
          continuation.resume(returning: value == .authorized)
        }
      }
      guard token == active else { return }
      guard allowed, recognizer.isAvailable else {
        unavailable()
        return
      }
      let request = SFSpeechURLRecognitionRequest(url: url)
      request.requiresOnDeviceRecognition = true
      request.shouldReportPartialResults = false
      recognition = recognizer.recognitionTask(with: request) { result, error in
        let value = result?.bestTranscription.formattedString ?? ""
        guard result?.isFinal == true || error != nil else { return }
        Task { @MainActor in
          guard self.token == active, self.working else { return }
          if error != nil || value.clean.isEmpty {
            self.unavailable()
            return
          }
          self.transcript = value
          self.working = false
          self.recognition = nil
          Self.clearOrphans()
        }
      }
      try? await Task.sleep(for: .seconds(18))
      if token == active && working { unavailable() }
    }
  }
  func unavailable() {
    recognition?.cancel()
    recognition = nil
    working = false
    Self.clearOrphans()
    message = tr(
      "No local transcript. Listen back or type your answer. Nothing has been scored.",
      "本机转写不可用。可试听或打字，尚未计分。")
  }
  static func mode(_ text: String, _ transcript: String) -> Delivery {
    transcript.isEmpty ? .typed : (text.clean == transcript.clean ? .voice : .corrected)
  }
}
