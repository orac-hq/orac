import OSLog
import Speech

/// The sound of "Orac". Apple's writer does not know this name, and writes eg
/// "Alright" or "Iraq" for it. So the device learns the sound by itself. It gets
/// nothing from outside for that, and nothing leaves it.
actor OwnName {
  /// All windows share it. Two that learn at the same time disturb each other.
  static let shared = OwnName()

  private let lesson: Lesson
  private var isLearning = false
  /// The language of the lesson, when the device has learnt it.
  private var language: Locale?

  /// On a Mac, Apple's writer can read no other folder of the app than this one.
  init(folder: URL = .temporaryDirectory.appending(path: "own-name")) {
    lesson = Lesson(folder: folder)
  }

  /// What the writer needs. It is `nil` until the device has learnt the name.
  func learnt(in language: Locale) -> SFSpeechLanguageModel.Configuration? {
    language == self.language && lesson.isThere ? lesson.learnt : nil
  }

  /// What the writer will need, also before the lesson.
  nonisolated var files: SFSpeechLanguageModel.Configuration { lesson.learnt }

  /// `rehearse` goes the whole way from a sound to its words with the new lesson.
  /// The lesson counts only when that works. Else a device that does not take it
  /// would write down nothing at all any more.
  func learn(in language: Locale, rehearse: @Sendable () async throws -> Void) async {
    guard learnt(in: language) == nil, !isLearning else { return }
    let log = Logger()
    guard Self.isKnown(in: language) else {
      return log.notice("No sound for the name in \(language.identifier, privacy: .public).")
    }
    guard !lesson.mustWait() else {
      return log.error("Two lessons for the name were not good. The next one waits for a day.")
    }
    isLearning = true
    defer { isLearning = false }
    do {
      try await Self.teach(lesson, in: language)
      try await rehearse()
      try lesson.end()
      self.language = language
      log.notice("The device has learnt the sound of its name.")
    } catch {
      log.error("The device did not learn the sound of its name: \(error, privacy: .public)")
    }
  }

  /// How people say it, in the letters of Apple's writer (X-SAMPA).
  private static let sound = #""O r\ { k"#

  /// Whether the language has these sounds. British English does, and so do those
  /// around it, eg the one of Australia. The r of an American is another one, but
  /// there the list of names is enough. The other languages have only that list.
  static func isKnown(in language: Locale) -> Bool {
    Set(SFCustomLanguageModelData.supportedPhonemes(locale: language))
      .isSuperset(of: sound.split(separator: " ").map(String.init))
  }

  /// The writer can hear another short word in the first sound of the name, eg
  /// in "For Orac, what is on?".
  static func clean(_ words: String) -> String {
    words.replacing(/^(Or|For),? (?=Orac\b)/, with: "")
  }

  /// Apple's part keeps its thread until the end. So this leaves the actor. Else
  /// a push on the microphone would wait for the lesson.
  @concurrent private static func teach(_ lesson: Lesson, in language: Locale) async throws {
    try await lesson.begin { file in
      // Sentences with the name do harm: the writer then leaves out other words.
      try await SFCustomLanguageModelData(locale: language, identifier: "orac", version: "1") {
        SFCustomLanguageModelData.CustomPronunciation(grapheme: "Orac", phonemes: [sound])
        SFCustomLanguageModelData.PhraseCount(phrase: "Orac", count: 100)
      }.export(to: file)
    }
    try await SFSpeechLanguageModel.prepareCustomLanguageModel(
      for: lesson.text, configuration: lesson.learnt)
  }
}
