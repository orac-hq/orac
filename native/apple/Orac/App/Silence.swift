/// What a person sees while no page is there. `Way.silence` says it for a window. The menu
/// bar of a Mac and Siri have the words for a silent house from here too.
enum Silence: Equatable {
  /// Why the app does not have the house by itself.
  enum Reason {
    /// No house has answered yet, and the app still looks for one.
    case notFound
    /// Nothing answers at the address that the person has typed.
    case noAnswer
    /// The person has said No to Apple's question about the home network.
    case notAllowed
    /// Home Assistant is there, but no Orac answers beside it. Most often, it lets
    /// no phone in yet.
    case closed
  }

  /// Nothing yet. Most pages come in a moment, and most gaps are over in one.
  case nothing
  /// The first start. Most houses answer in a moment.
  case starting
  /// The first start takes longer, eg on a computer that has a lot to do.
  case looking
  case reconnecting
  case down
  /// Which house? The person pushes a name or types an address.
  case which(Reason?)

  /// A page that has lost Orac says the same two lines, and a test compares them.
  var words: String {
    switch self {
    case .nothing, .starting, .which(nil): ""
    case .looking, .which(.notFound): "Looking for Orac…"
    case .reconnecting: "Reconnecting…"
    case .down: "The connection is down."
    case .which(.noAnswer): "No answer at this address."
    case .which(.notAllowed): "Orac has no access to the local network."
    case .which(.closed): "No Orac answers here."
    }
  }

  /// The words that VoiceOver says by itself, because a person has to act on them.
  var alert: String? {
    switch self {
    case .looking, .which(.notFound), .reconnecting: nil
    default: words.isEmpty ? nil : words
    }
  }

  /// What a person can do about it. A test compares the names with those in Orac.
  var help: String? {
    guard self == .which(.closed) else { return nil }
    return "An administrator opens Orac in Home Assistant, pushes the cog on the page Rooms, "
      + "and turns on “Let phones and tablets in”."
  }
}
