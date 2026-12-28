/// What a page of Orac can say to the app, eg that a person has pushed the name of the
/// house. `Pages` hears it. `assets/js/messages.json` says what each word means, and a
/// test compares the words there with these.
///
/// An old app can meet a new Orac, and a new app an old one. A word that one side does
/// not know does nothing there. So a new word needs a name of its own, and a word that is
/// there keeps its meaning.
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

/// What the app can say to a page, with `Pages.tell`. With `can`, it says which words of
/// the page it takes on this device. So a page shows no key that would do nothing.
enum FromApp: String, CaseIterable {
  case can
  case fingers
  case ask
  case heard
  case leave
}
