import AVFoundation
import Speech
import Synchronization
import XCTest

@testable import Orac

/// Apple's writer on this Mac. The Mac speaks to it without a loudspeaker, and
/// no test uses the microphone.
@MainActor
final class EarTests: XCTestCase {
  private let voice = Voice()
  private let british = Locale(identifier: "en_GB")
  private var heard: [String] = []

  /// An ear for what the voice says. It has learnt nothing yet.
  private func ear() async throws -> DeviceEar {
    let isHere = await DictationTranscriber.installedLocales.contains(british)
    try XCTSkipUnless(isHere, "This Mac has no British English, and the test loads nothing.")
    // As after the first push on the microphone.
    try await AssetInventory.reserve(locale: british)
    return DeviceEar(
      sound: { [sound = voice.sound] in sound }, languages: ["en-GB"], ownName: ownName())
  }

  private func ownName() -> OwnName {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    return OwnName(folder: folder)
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

  func testTheDeviceLearnsItsOwnName() async throws {
    let ear = try await ear()
    await ear.learn()
    await voice.say("Orac, what is on in the kitchen?")
    voice.end()
    // The name is not among the names, so it comes from the lesson. It is also the
    // very first sound.
    try await ear.listen(for: ["Kitchen"]) { heard.append($0) }
    XCTAssertEqual(heard.last, "Orac, what is on in the kitchen?")
  }

  /// Apple's part needs only half the time for files that it knows.
  func testTheNextStartOfTheAppTakesTheSameFiles() async throws {
    let ear = try await ear()
    await ear.learn()
    let first = try await model(of: ear.ownName)
    let made = try date(of: first)
    let next = OwnName(folder: first.deletingLastPathComponent())
    await DeviceEar(languages: ["en-GB"], ownName: next).learn()
    let second = try await model(of: next)
    XCTAssertEqual(second, first)
    XCTAssertEqual(try date(of: second), made)
  }

  private func model(of name: OwnName) async throws -> URL {
    let learnt = await name.learnt(in: british)
    return try XCTUnwrap(learnt).languageModel
  }

  private func date(of file: URL) throws -> Date? {
    try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
  }

  /// The app has not asked Apple for this English yet, so it is not here for the app.
  func testALessonLoadsNoLanguage() async throws {
    let african = Locale(identifier: "en_ZA")
    XCTAssertTrue(OwnName.isKnown(in: african))
    let before = await AssetInventory.reservedLocales
    try XCTSkipIf(before.contains(african), "The app has this English already.")
    let ear = DeviceEar(languages: ["en-ZA"], ownName: ownName())
    await ear.learn()
    let learnt = await ear.ownName.learnt(in: african)
    XCTAssertNil(learnt)
    let after = await AssetInventory.reservedLocales
    XCTAssertEqual(Set(after), Set(before))
  }

  func testNobodyWaitsForTheLesson() async throws {
    let ear = try await ear()
    let (isOver, over) = AsyncStream.makeStream(of: Void.self)
    let lesson = Task { [ownName = ear.ownName] in
      await ownName.learn(in: british) { for await _ in isOver {} }
    }
    await voice.say("Turn on the lamp in the kitchen.")
    voice.end()
    try await ear.listen(for: []) { heard.append($0) }
    XCTAssertEqual(heard.last?.lowercased(), "turn on the lamp in the kitchen")
    over.finish()
    await lesson.value
  }

  func testALessonThatTheEarDoesNotTakeDoesNotCount() async throws {
    let ownName = try await ear().ownName
    await ownName.learn(in: british) { throw Trouble.other }
    let learnt = await ownName.learnt(in: british)
    XCTAssertNil(learnt)
  }

  func testOnlyALanguageWithTheseSoundsLearnsTheName() {
    XCTAssertTrue(OwnName.isKnown(in: Locale(identifier: "en_AU")))
    XCTAssertFalse(OwnName.isKnown(in: Locale(identifier: "en_US")))
    XCTAssertFalse(OwnName.isKnown(in: Locale(identifier: "de_DE")))
  }

  func testAShortWordInTheFirstSoundOfTheNameGoes() {
    XCTAssertEqual(OwnName.clean("For Orac, what is on?"), "Orac, what is on?")
    XCTAssertEqual(OwnName.clean("Or Orac add milk"), "Orac add milk")
    XCTAssertEqual(OwnName.clean("Or turn off the lamp"), "Or turn off the lamp")
    XCTAssertEqual(OwnName.clean("A cake for Orac"), "A cake for Orac")
  }

  /// Else the music that played before would stay quiet.
  func testASoundThatDoesNotStartEndsWhatItHasBegun() {
    let stopped = expectation(description: "it ends once")
    XCTAssertThrowsError(
      try Sound(
        pieces: Sound.nothing.pieces, start: { throw Trouble.other }, stop: { stopped.fulfill() }))
    wait(for: [stopped], timeout: 0)
  }

  /// Two windows of the app can listen at the same time, eg on an iPad.
  func testTheEndOfOneMicrophoneLeavesTheOtherOneOn() throws {
    let off = Mutex(0)
    let shared = SharedSession { off.withLock { $0 += 1 } }
    let (first, second) = (NSObject(), NSObject())
    try shared.begin(first) {}
    XCTAssertThrowsError(try shared.begin(second) { throw Trouble.other })
    shared.end(first)
    shared.end(first)
    XCTAssertEqual(off.withLock { $0 }, 0)
    shared.end(second)
    XCTAssertEqual(off.withLock { $0 }, 1)
  }

  func testADeviceListensInTheFirstLanguageThatItKnows() async {
    let unknown = await DeviceEar(languages: ["tlh"]).canListen
    XCTAssertFalse(unknown)
    let known = DeviceEar(languages: ["tlh", "en-GB", "en-US"])
    let (language, canListen) = (await known.language, await known.canListen)
    XCTAssertEqual(language?.identifier(.bcp47), "en-GB")
    XCTAssertTrue(canListen)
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
