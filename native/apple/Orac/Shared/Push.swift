import AppIntents
import Observation

/// A push on a key that shows if its thing is on.
struct TurnKey: SetValueIntent {
  static let title: LocalizedStringResource = "Turn a key on or off"
  static let isDiscoverable = false
  static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

  @Parameter(title: "Key") var key: Key?
  @Parameter(title: "On") var value: Bool

  init() {}
  init(_ key: Key?) { self.key = key }

  func perform() async throws -> some IntentResult {
    if let key { try await push(key, key.turn(from: !value)) }
    return .result()
  }
}

/// A push on a key that shows only its name.
struct PushKey: AppIntent {
  static let title: LocalizedStringResource = "Push a key"
  static let isDiscoverable = false
  static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

  @Parameter(title: "Key") var key: Key

  init() {}
  init(_ key: Key) { self.key = key }

  func perform() async throws -> some IntentResult {
    try await push(key, nil)
    return .result()
  }
}

extension AppIntent {
  @MainActor fileprivate func push(_ key: Key, _ turn: Key.Turn?) async throws {
    switch await Keyring().push(key, turn) {
    case .done(let state): Pushes().keep(key, state)
    case .asks:
      let question = Questions.shared.ask(key, turn)
      do { try await continueInForeground(alwaysConfirm: false) } catch {
        Questions.shared.forget(question)
        throw error
      }
    }
    Keyring.showAgain()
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

  private(set) var waiting: Question?
  @ObservationIgnored private weak var asker: AnyObject?

  @discardableResult
  func ask(_ key: Key, _ turn: Key.Turn?, for time: Duration = .seconds(60)) -> Question {
    let question = Question(key: key, turn: turn, until: .now + time)
    (waiting, asker) = (question, nil)
    return question
  }

  /// A person can see two windows, and only the first one that wants to ask does
  /// it.
  func isFor(_ window: AnyObject) -> Bool {
    asker = asker ?? window
    return asker === window
  }

  func forget(_ question: Question) { if question == waiting { waiting = nil } }
}
