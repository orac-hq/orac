// The words between the page and the app. `assets/js/messages.json` says what
// each one means, and a test compares it with these.

enum FromPage: String, CaseIterable {
  case ready
  case tick

  init?(_ word: Any?) {
    guard let word = word as? String else { return nil }
    self.init(rawValue: word)
  }
}

enum FromApp: String, CaseIterable {
  case fingers
}
