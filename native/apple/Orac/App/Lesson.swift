import CryptoKit
import Speech

/// The files of a lesson for Apple's writer. When one of them is missing, Apple's
/// part does not say so, and the lesson teaches nothing. When one is broken, Apple's
/// part can work on it without an end. So a good lesson gets a seal, and the app takes
/// its files again only while they fit the seal.
struct Lesson {
  let folder: URL

  /// What the device learns.
  var text: URL { folder.appending(path: "text") }
  /// What Apple's part makes of the text.
  private var model: URL { folder.appending(path: "model") }
  private var words: URL { folder.appending(path: "words") }

  /// What the writer needs.
  var learnt: SFSpeechLanguageModel.Configuration {
    .init(languageModel: model, vocabulary: words)
  }

  /// The system can empty the folder while nobody uses the app.
  var isThere: Bool {
    [model, words].allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
  }

  /// A lesson that was not good can have ended the app, or the device does not take
  /// it. The next one could do the same. So a day has at most two of them.
  func mustWait(at now: Date = .now) -> Bool { open(at: now).count >= 2 }

  /// `write` puts the text into a file. When it is the same text as the last time, all
  /// files stay, because Apple's part needs only half the time then.
  func begin(at now: Date = .now, _ write: (URL) async throws -> Void) async throws {
    let files = FileManager.default
    let isWhole = isWhole
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    // Before anything of Apple runs, because that can end the app.
    try close(Seal(begun: open(at: now) + [now]))

    let new = folder.appending(path: "new")
    try await write(new)
    if !isWhole || !files.contentsEqual(atPath: text.path, andPath: new.path) {
      for old in [text, model, words] { try? files.removeItem(at: old) }
      try files.moveItem(at: new, to: text)
    }
  }

  /// The lesson is good.
  func end() throws { try close(Seal(content: content())) }

  private var isWhole: Bool {
    guard let content = seal.content else { return false }
    return content == (try? self.content())
  }

  private func content() throws -> Data {
    var hash = SHA256()
    for file in [text, model, words] { hash.update(data: try Data(contentsOf: file)) }
    return Data(hash.finalize())
  }
}

// MARK: The seal

extension Lesson {
  private struct Seal: Codable {
    /// When the lessons began that were not good, since the last good one.
    var begun: [Date] = []
    /// What the files of a good lesson have in them.
    var content: Data?
  }

  private var place: URL { folder.appending(path: "seal") }

  private var seal: Seal {
    (try? JSONDecoder().decode(Seal.self, from: Data(contentsOf: place))) ?? Seal()
  }

  private func close(_ seal: Seal) throws {
    try JSONEncoder().encode(seal).write(to: place, options: .atomic)
  }

  private func open(at now: Date) -> [Date] {
    seal.begun.filter { abs($0.timeIntervalSince(now)) < 24 * 60 * 60 }
  }
}
