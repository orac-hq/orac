import AVFoundation
import Speech
import XCTest

@testable import Orac

/// Apple's writer on this Mac. The Mac speaks to it without a loudspeaker, and
/// no test uses the microphone.
@MainActor
final class EarTests: XCTestCase {
  private let voice = Voice()
  private var heard: [String] = []

  /// An ear for what the voice says.
  private func ear() async throws -> DeviceEar {
    let isHere = await DictationTranscriber.installedLocales.contains(Locale(identifier: "en_GB"))
    try XCTSkipUnless(isHere, "This Mac has no British English, and the test loads nothing.")
    return DeviceEar(sound: { [sound = voice.sound] in sound }, languages: ["en-GB"])
  }

  func testTheDeviceWritesDownWhatItHears() async throws {
    let ear = try await ear()
    await voice.say("Turn on the lamp in the kitchen.")
    voice.end()
    try await ear.listen(for: ["Kitchen", "Lamp"]) { heard.append($0) }
    XCTAssertEqual(heard.first, "")
    XCTAssertEqual(heard.last?.lowercased(), "turn on the lamp in the kitchen")
    try await until("the microphone is off") { voice.isOff }
  }

  func testTheFirstWordsStayAfterALongPause() async throws {
    let ear = try await ear()
    await voice.say("Turn both off.")
    voice.isQuiet(for: 4)
    await voice.say("And turn on the lamp in the kitchen.")
    voice.end()
    try await ear.listen(for: []) { heard.append($0) }
    let words = try XCTUnwrap(heard.last?.lowercased())
    XCTAssertTrue(words.hasPrefix("turn both off"), words)
    XCTAssertTrue(words.hasSuffix("the lamp in the kitchen"), words)
  }

  func testTheMicrophoneGoesOffWhenSomebodyStopsTheListening() async throws {
    let ear = try await ear()
    await voice.say("Turn both off.")
    let listening = Task { try await ear.listen(for: []) { heard.append($0) } }
    try await until("some words are there") { (heard.last ?? "") != "" }
    XCTAssertFalse(voice.isOff)
    listening.cancel()
    try await until("the microphone is off") { voice.isOff }
    _ = await listening.result
  }

  func testADeviceListensInTheFirstLanguageThatItKnows() async {
    let unknown = await DeviceEar(languages: ["tlh"]).canListen
    XCTAssertFalse(unknown)
    let known = await DeviceEar(languages: ["tlh", "en-GB"]).canListen
    XCTAssertTrue(known)
  }
}

/// What the Mac says, in the place of the microphone.
@MainActor
private final class Voice {
  /// Somebody has stopped the sound.
  private(set) var isOff = false
  private let pieces: AsyncStream<Sound.Piece>
  private let out: AsyncStream<Sound.Piece>.Continuation
  private let mouth = AVSpeechSynthesizer()
  private var format: AVAudioFormat?

  init() { (pieces, out) = AsyncStream.makeStream() }

  var sound: Sound {
    Sound(pieces: pieces) { Task { @MainActor in self.isOff = true } }
  }

  func say(_ words: String) async {
    let line = AVSpeechUtterance(string: words)
    line.voice = AVSpeechSynthesisVoice(language: "en-GB")
    let (said, end) = AsyncStream.makeStream(of: Sound.Piece.self)
    let last = LastWord(end)
    mouth.delegate = last
    mouth.write(line) { buffer in
      guard let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 else { return }
      end.yield(Sound.Piece(buffer: buffer))
    }
    for await piece in said {
      format = piece.buffer.format
      out.yield(piece)
    }
    withExtendedLifetime(last) {}
  }

  func isQuiet(for seconds: Double) {
    guard let format else { return }
    let frames = AVAudioFrameCount(format.sampleRate * seconds)
    guard let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
    silence.frameLength = frames
    out.yield(Sound.Piece(buffer: silence))
  }

  func end() { out.finish() }
}

/// Ends the sound when the Mac has said all its words. An empty piece of sound
/// did that too, but it does not come any more since macOS 27.3.1.
private final class LastWord: NSObject, AVSpeechSynthesizerDelegate {
  private let end: AsyncStream<Sound.Piece>.Continuation

  init(_ end: AsyncStream<Sound.Piece>.Continuation) { self.end = end }

  func speechSynthesizer(_: AVSpeechSynthesizer, didFinish _: AVSpeechUtterance) { end.finish() }
}
