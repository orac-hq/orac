import Foundation
import OSLog
import Observation

/// Why the phone does not listen.
enum Trouble: Error {
  /// The person has said No to the microphone.
  case notAllowed
  /// The device does not have the language of the person, and could not get it.
  case noLanguage
  case other

  var words: String {
    switch self {
    case .notAllowed: "Orac has no access to the microphone."
    case .noLanguage: "This device could not get your language from Apple. Is it on the internet?"
    case .other: "The microphone did not work."
    }
  }
}

extension UserDefaults {
  /// The switch `Send what I say to Claude`. A change of it also reaches the app
  /// when it comes from the settings of the phone.
  @objc fileprivate dynamic var claude: Bool { bool(forKey: Talk.yes) }
}

/// A person talks to Orac on a page. First the app asks if the words may go to
/// Anthropic. Then it writes down what the person says. The page has the words,
/// and only the person sends them.
@MainActor @Observable
final class Talk {
  struct Patience {
    /// It listens no longer than this after the last new word.
    var afterWord = Duration.seconds(15)
    /// It never listens longer than this, eg when a television goes on talking.
    var inAll = Duration.seconds(60)
  }

  /// Where the switch is kept. `Settings.bundle` has the same word.
  nonisolated static let yes = #keyPath(UserDefaults.claude)
  nonisolated static let hasAllowed = "hasAllowedClaude"

  /// While this is true, the question about Anthropic is on the screen.
  var isAsking = false
  var trouble: Trouble?
  let ear: any Ear

  /// Gets all the words so far, and whether the phone still listens.
  @ObservationIgnored var tell: (String, Bool) -> Void = { _, _ in }
  /// Closes the chat, which is behind the question.
  @ObservationIgnored var leave: () -> Void = {}
  /// Closes the chat, if it is open.
  @ObservationIgnored var close: () -> Void = {}

  @ObservationIgnored private let patience: Patience
  @ObservationIgnored private let memory: UserDefaults
  @ObservationIgnored private var watching: NSKeyValueObservation?
  @ObservationIgnored private var wasAllowed = false
  @ObservationIgnored private var names: [String]?
  @ObservationIgnored private var words = ""
  /// The microphone is on.
  @ObservationIgnored private var hears = false
  /// The talks that have not given the microphone back yet.
  @ObservationIgnored private var talks = 0
  @ObservationIgnored private var listening: Task<Void, Never>?
  @ObservationIgnored private var limit: Task<Void, any Error>?
  @ObservationIgnored private var silence: Task<Void, any Error>?

  init(
    ear: any Ear = DeviceEar(), patience: Patience = Patience(), memory: UserDefaults = .standard
  ) {
    (self.ear, self.patience, self.memory) = (ear, patience, memory)
    wasAllowed = isAllowed
    watching = memory.observe(\.claude) { [weak self] _, _ in
      Task { @MainActor in self?.switched() }
    }
  }

  /// The question says all that goes to Anthropic, and the switch has only a
  /// name. So the switch counts only after a first yes to the question.
  nonisolated static func isAllowed(in memory: UserDefaults) -> Bool {
    memory.claude && memory.bool(forKey: hasAllowed)
  }

  private var isAllowed: Bool {
    get { Self.isAllowed(in: memory) }
    set {
      memory.set(newValue, forKey: Self.yes)
      if newValue { memory.set(true, forKey: Self.hasAllowed) }
      wasAllowed = newValue
    }
  }

  /// A person who takes the yes back has no chat any more. The next push on the
  /// microphone asks again.
  private func switched() {
    defer { wasAllowed = isAllowed }
    guard wasAllowed, !isAllowed else { return }
    stop()
    close()
  }

  /// The device learns the name of Orac while nobody talks. Only a person who has
  /// said yes needs it.
  func learn() {
    guard isAllowed, talks == 0 else { return }
    Task(priority: .utility) { [ear] in await ear.learn() }
  }

  /// The page of the chat is there.
  func open() { isAsking = !isAllowed }

  /// The person has pushed the microphone. While the question is on the screen,
  /// that waits.
  func listen(for names: [String]) {
    self.names = names
    if isAllowed { start() }
  }

  /// A No closes the chat, so no word goes to Anthropic. The next push on the
  /// microphone asks again.
  func answer(_ isYes: Bool) {
    (isAsking, isAllowed) = (false, isYes)
    if isYes {
      start()
    } else {
      stop()
      leave()
    }
  }

  /// The page wants no more words.
  func stop() {
    (names, hears) = (nil, false)
    for task in [limit, silence] { task?.cancel() }
    listening?.cancel()
  }

  /// The person has gone to another app. Before the first sound, it is only
  /// Apple's question about the microphone that is in front.
  func leaveApp() { if hears { end() } }

  /// The phone listens no more. The page keeps the words that it has.
  func end() {
    guard listening?.isCancelled == false else { return }
    stop()
    tell("", false)
  }

  private func start() {
    guard let names else { return }
    stop()
    words = ""
    talks += 1
    listening = Task { [weak self, ear, before = listening] in
      // The microphone is free then, and the lesson helps the next talk.
      defer {
        self?.talks -= 1
        self?.learn()
      }
      // The time before first gives the microphone back.
      await before?.value
      guard !Task.isCancelled else { return }
      do {
        try await ear.listen(for: names) { words in
          if !Task.isCancelled { self?.heard(words) }
        }
      } catch {
        if !Task.isCancelled { self?.failed(error) }
      }
      if !Task.isCancelled { self?.end() }
    }
    limit = .later(patience.inAll) { [weak self] in self?.end() }
  }

  private func heard(_ words: String) {
    hears = true
    tell(words, true)
    guard words != self.words else { return }
    self.words = words
    silence?.cancel()
    silence = .later(patience.afterWord) { [weak self] in self?.end() }
  }

  private func failed(_ why: any Error) {
    trouble = why as? Trouble ?? .other
    // The log of a device hides an error, except when the app shows it. No word
    // of the person is in this one.
    Logger().error("The microphone did not work: \(why, privacy: .public)")
  }
}
