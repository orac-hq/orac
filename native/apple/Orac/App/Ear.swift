import AVFoundation
import Speech

/// Hears a person, and writes it down.
protocol Ear: Sendable {
  /// Whether this device can write down a language of the person.
  var canListen: Bool { get async }

  /// Gives all the words so far, again and again, until its task ends. The
  /// first time comes before the first word, when the microphone is on.
  func listen(for names: [String], heard: @MainActor @Sendable (String) -> Void) async throws
}

/// Apple's own writer, on the device itself. No sound leaves it.
struct DeviceEar: Ear {
  var sound: @Sendable () async throws -> Sound = Sound.microphone
  /// The languages of the person, the first one first.
  var languages = Locale.preferredLanguages

  var canListen: Bool { get async { await language != nil } }

  private var language: Locale? {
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

    let writer = DictationTranscriber(locale: language, preset: .progressiveShortDictation)
    let shaper = Shaper(try await load(writer))
    let analyzer = SpeechAnalyzer(modules: [writer])
    let context = AnalysisContext()
    context.contextualStrings[.general] = names
    try await analyzer.setContext(context)

    async let end: Void = write(sound.pieces.map(shaper.shape), with: analyzer)
    var settled = ""
    for try await result in writer.results {
      let words = settled + String(result.text.characters)
      if result.isFinal { settled = words }
      await heard(words)
    }
    try await end
  }

  /// A device gets each language from Apple once. Most have the one of their
  /// person already, because the keyboard uses the same.
  private func load(_ writer: DictationTranscriber) async throws -> AVAudioFormat {
    do {
      try await AssetInventory.assetInstallationRequest(supporting: [writer])?.downloadAndInstall()
    } catch let why as CancellationError {
      throw why
    } catch {
      throw Trouble.noLanguage
    }
    let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [writer])
    guard let format else { throw Trouble.noLanguage }
    return format
  }

  private func write(
    _ sound: some AsyncSequence<AnalyzerInput, any Error> & Sendable,
    with analyzer: SpeechAnalyzer
  ) async throws {
    do {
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
