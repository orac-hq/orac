import AppIntents
import Observation

/// A push on a key that shows if its thing is on (`OneKey`).
struct TurnKey: SetValueIntent {
  static let title: LocalizedStringResource = "Turn a button on or off"
  static let isDiscoverable = false
  static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

  @Parameter(title: "Button") var key: Key?
  @Parameter(title: "On") var value: Bool

  init() {}
  init(_ key: Key?) { self.key = key }

  func perform() async throws -> some IntentResult {
    if let key { try await push(key, key.turn(from: !value)) }
    return .result()
  }
}

/// A push on a key that shows only its name (`FourKeys`).
struct PushKey: AppIntent {
  static let title: LocalizedStringResource = "Push a button"
  static let isDiscoverable = false
  static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

  @Parameter(title: "Button") var key: Key

  init() {}
  init(_ key: Key) { self.key = key }

  func perform() async throws -> some IntentResult {
    try await push(key, nil)
    return .result()
  }
}

extension AppIntent {
  @MainActor fileprivate func push(_ key: Key, _ turn: Key.Turn?) async throws {
    try await Keyring().push(key, turn, askingWith: .shared) {
      try await continueInForeground(alwaysConfirm: false)
    }
    Keyring.showAgain()
  }
}

extension Keyring {
  /// A push while the app is not in front. `comeToTheFront` throws when the system does
  /// not bring the app there. Then nobody asks, also not when the person opens the app
  /// later.
  func push(
    _ key: Key, _ turn: Key.Turn?, askingWith questions: Questions,
    comeToTheFront: () async throws -> Void
  ) async throws {
    switch await push(key, turn) {
    case .done(let state): Pushes(memory: memory).keep(key, state)
    case .asks:
      let question = questions.ask(key, turn)
      do { try await comeToTheFront() } catch {
        questions.forget(question)
        throw error
      }
    }
  }
}

/// A push that needs a yes first. The app comes to the front, and its page asks
/// (`Way.askPage`).
@MainActor @Observable
final class Questions {
  struct Question: Equatable {
    let key: Key
    let turn: Key.Turn?
    /// After this, the person does not mean it any more.
    let until: ContinuousClock.Instant
  }

  static let shared = Questions()
  /// How long a push waits for its page. The page then waits as long again until Orac has
  /// heard of the push (`ASK_WAITS` in `assets/js/hands.js`), so a question can come almost
  /// two minutes after the push.
  static let patience = Duration.seconds(60)

  private(set) var waiting: Question?
  @ObservationIgnored private weak var asker: AnyObject?

  @discardableResult
  func ask(_ key: Key, _ turn: Key.Turn?, for time: Duration = patience) -> Question {
    let question = Question(key: key, turn: turn, until: .now + time)
    (waiting, asker) = (question, nil)
    return question
  }

  /// A person can see two windows, and only the first one that wants to ask gets the
  /// question.
  func give(to window: AnyObject) -> Question? {
    guard let waiting else { return nil }
    asker = asker ?? window
    return asker === window ? waiting : nil
  }

  func forget(_ question: Question) { if question == waiting { waiting = nil } }
}
