// The words between the page and the app. `assets/js/messages.json` says what
// each one means, and a test compares it with these.

enum FromPage: String, CaseIterable {
  case ready
  case lost
  case tick
  case chat
  case listen
  case stop
  case houses
  case camera

  init?(_ word: Any?) {
    guard let word = word as? String else { return nil }
    self.init(rawValue: word)
  }
}

enum FromApp: String, CaseIterable {
  case can
  case fingers
  case ask
  case heard
  case leave
}
