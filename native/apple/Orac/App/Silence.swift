/// What a person reads while no page is there.
enum Silence: Equatable {
  /// Nothing yet. Most pages come in a moment.
  case nothing
  /// Where is the house? `isWrong` is true when nothing answers at the address
  /// that a person has typed.
  case address(isWrong: Bool)
  case reconnecting
  case down

  /// `isKnown` is true for a house that has answered before.
  init(_ stage: Pages.Stage, isKnown: Bool) {
    self =
      switch (stage, isKnown) {
      case (.nowhere, _), (.opening, false): .address(isWrong: false)
      case (.reconnecting, false), (.down, false): .address(isWrong: true)
      case (.reconnecting, true): .reconnecting
      case (.down, true): .down
      case (.opening, true), (.open, _): .nothing
      }
  }

  /// A page that has lost Orac says the same two lines, and a test compares them.
  var words: String {
    switch self {
    case .nothing, .address(isWrong: false): ""
    case .address(isWrong: true): "No answer at this address."
    case .reconnecting: "Reconnecting…"
    case .down: "The connection is down."
    }
  }
}
