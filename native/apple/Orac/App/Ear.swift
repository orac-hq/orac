import AVFAudio
import OSLog
import Speech

/// Hears a person, and writes it down. `Talk` has one for the chat, and in a test that is
/// a made-up one.
protocol Ear: Sendable {
  /// Whether this device can write down a language of the person.
  var canListen: Bool { get async }

  /// Learns the name of Orac. Nobody waits for that.
  func learn() async

  /// Gives all the words so far, again and again, until its task ends. The
  /// first time comes before the first word, when the microphone is on.
  func listen(for names: [String], heard: @MainActor @Sendable (String) -> Void) async throws
}

/// Apple's own writer, on the device itself. No sound leaves it. `OwnName` teaches it the
/// name of Orac, and the page gives it the names of the rooms and the things (`listen`).
struct DeviceEar: Ear {
  var sound: @Sendable () async throws -> Sound = Sound.microphone
  /// The languages of the person, the first one first.
  var languages = Locale.preferredLanguages
  var ownName = OwnName.shared

  var canListen: Bool { get async { await language != nil } }

  /// A lesson loads nothing from Apple. When this device does not have the language,
  /// a person who talks gets it, and the lesson comes after that.
  func learn() async {
    guard let language = await language, await ownName.learnt(in: language) == nil else { return }
    let writer = writer(of: language, with: ownName.files)
    let state = await AssetInventory.status(forModules: [writer])
    guard state == .installed else {
      return Logger().notice(
        "No lesson for the name: the language is \(String(describing: state), privacy: .public).")
    }
    await ownName.learn(in: language) {
      try await write(down: .nothing, by: writer, for: []) { _ in }
    }
  }

  var language: Locale? {
    get async {
      for name in languages {
        let locale = Locale(identifier: name)
        if let known = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
          return known
        }
      }
      return nil
    }
  }

  func listen(for names: [String], heard: @MainActor @Sendable (String) -> Void) async throws {
    guard let language = await language else { throw Trouble.noLanguage }
    // The microphone comes first. So it also has what a person says while the
    // device loads the language.
    let sound = try await sound()
    defer { sound.stop() }
    await heard("")
    let writer = writer(of: language, with: await ownName.learnt(in: language))
    try await load(writer)
    try await write(down: sound, by: writer, for: names, heard: heard)
  }

  private func writer(
    of language: Locale, with lesson: SFSpeechLanguageModel.Configuration?
  ) -> DictationTranscriber {
    var way = DictationTranscriber.Preset.progressiveShortDictation
    if let lesson { way.contentHints.insert(.customizedLanguage(modelConfiguration: lesson)) }
    return DictationTranscriber(locale: language, preset: way)
  }

  private func write(
    down sound: Sound, by writer: DictationTranscriber, for names: [String],
    heard: @MainActor @Sendable (String) -> Void
  ) async throws {
    let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [writer])
    guard let format else { throw Trouble.noLanguage }
    let shaper = Shaper(format)
    let analyzer = SpeechAnalyzer(modules: [writer])
    let context = AnalysisContext()
    context.contextualStrings[.general] = names
    try await analyzer.setContext(context)

    async let end: Void = give(
      sound.pieces.map(shaper.shape), after: quiet(in: format), to: analyzer)
    var settled = ""
    for try await result in writer.results {
      let words = settled + String(result.text.characters)
      if result.isFinal { settled = words }
      await heard(OwnName.clean(words))
    }
    try await end
  }

  /// A device gets each language from Apple once. Most have the one of their
  /// person already, because the keyboard uses the same.
  private func load(_ writer: DictationTranscriber) async throws {
    do {
      try await AssetInventory.assetInstallationRequest(supporting: [writer])?.downloadAndInstall()
    } catch let why as CancellationError {
      throw why
    } catch {
      Logger().error("The language did not load: \(error, privacy: .public)")
      throw Trouble.noLanguage
    }
  }

  /// The writer often misses the name of Orac when it is the very first sound that
  /// it hears. So a moment without a sound comes before what the person says.
  private func quiet(in format: AVAudioFormat) -> AsyncStream<AnalyzerInput> {
    AsyncStream { out in
      let frames = AVAudioFrameCount(format.sampleRate * 0.3)
      if let quiet = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) {
        quiet.frameLength = frames
        for part in UnsafeMutableAudioBufferListPointer(quiet.mutableAudioBufferList) {
          if let sound = part.mData { memset(sound, 0, Int(part.mDataByteSize)) }
        }
        out.yield(AnalyzerInput(buffer: quiet))
      }
      out.finish()
    }
  }

  private func give(
    _ sound: some AsyncSequence<AnalyzerInput, any Error> & Sendable,
    after quiet: AsyncStream<AnalyzerInput>, to analyzer: SpeechAnalyzer
  ) async throws {
    do {
      _ = try await analyzer.analyzeSequence(quiet)
      let end = try await analyzer.analyzeSequence(sound)
      if let end { return try await analyzer.finalizeAndFinish(through: end) }
      await analyzer.cancelAndFinishNow()
    } catch {
      await analyzer.cancelAndFinishNow()
      throw error
    }
  }
}

/// Brings sound into the form that the writer takes. One task uses it, piece
/// after piece.
private final class Shaper: @unchecked Sendable {
  private let format: AVAudioFormat
  private var converter: AVAudioConverter?

  init(_ format: AVAudioFormat) { self.format = format }

  @Sendable func shape(_ piece: Sound.Piece) throws -> AnalyzerInput {
    let (from, frames) = (piece.buffer.format, Double(piece.buffer.frameLength))
    // Another microphone can take over, eg the one of a headset.
    if converter?.inputFormat != from { converter = AVAudioConverter(from: from, to: format) }
    let room = AVAudioFrameCount((frames * format.sampleRate / from.sampleRate).rounded(.up)) + 1
    guard let converter, let shaped = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room)
    else { throw Trouble.other }

    var why: NSError?
    nonisolated(unsafe) var rest: AVAudioPCMBuffer? = piece.buffer
    converter.convert(to: shaped, error: &why) { _, status in
      defer { rest = nil }
      status.pointee = rest == nil ? .noDataNow : .haveData
      return rest
    }
    if let why { throw why }
    return AnalyzerInput(buffer: shaped)
  }
}
