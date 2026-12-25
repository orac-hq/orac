/// What a person sees while no page is there.
enum Silence: Equatable {
  /// Why the app does not have the house by itself.
  enum Reason {
    /// Nothing answers at the address that the person has typed.
    case noAnswer
    /// The person has said No to Apple's question about the home network.
    case notAllowed
    /// Home Assistant is there, but no Orac answers beside it. Most often, it lets
    /// no phone in yet.
    case closed
  }

  /// Nothing yet. Most pages come in a moment.
  case nothing
  /// The first start: the app looks for the house.
  case looking
  case reconnecting
  case down
  /// Which house? The person pushes a name or types an address.
  case which(Reason?)

  /// A page that has lost Orac says the same two lines, and a test compares them.
  var words: String {
    switch self {
    case .nothing, .looking, .which(nil): ""
    case .reconnecting: "Reconnecting…"
    case .down: "The connection is down."
    case .which(.noAnswer): "No answer at this address."
    case .which(.notAllowed): "Orac has no access to the local network."
    case .which(.closed): "No Orac answers here."
    }
  }

  /// The words that VoiceOver says by itself, because a person has to act on them.
  var alert: String? { words.isEmpty || self == .reconnecting ? nil : words }

  /// What a person can do about it. A test compares the names with those in Orac.
  var help: String? {
    guard self == .which(.closed) else { return nil }
    return "An administrator opens Orac in Home Assistant, pushes the cog on the page Rooms, "
      + "and turns on “Let phones and tablets in”."
  }
}
