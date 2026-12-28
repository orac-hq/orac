import AppIntents

/// A key outside the pages: on the Lock Screen, in the Control Center or on the
/// Home Screen. It does what a push on its tile does (`OracWeb.AppKeys`).
struct Key: AppEntity, Codable, Hashable {
  /// The words that Orac has for the state of a thing (`Orac.House.Device`).
  enum State: String, Codable, CaseIterable {
    case on
    case off
    case changing
    case failed
    case noAnswer = "no_answer"
  }

  /// A push that turns a thing on or off, however it is now. Any other push does
  /// what a push on the tile does.
  enum Turn: String {
    case on
    case off
  }

  /// How a key is at one moment. Orac does not always know the state.
  struct Now: Equatable {
    let key: Key
    let state: State?
    /// The person has just pushed the key, and this came of it.
    var isAnswer = false
  }

  struct Room: Equatable, Identifiable {
    /// It stays the same when the room gets another name.
    struct ID: Codable, Hashable {
      let house: String
      let path: String
    }

    let id: ID
    let name: String
    let keys: [Now]
    /// Its house does not answer. So the app knows these keys from before, and not how
    /// they are.
    var isRemembered = false
  }

  /// The id of the house.
  let house: String
  /// The id in that house, eg `home/kitchen/lights`.
  let path: String
  let name: String
  let room: String
  /// The id of the room in that house, eg `home/kitchen`.
  let roomPath: String
  /// What the thing is, eg `["group", "light"]`.
  let types: [String]

  var id: String { Self.start(of: house) + path }

  /// The start of the id of each key in a house. The id of the house has no `/` in it.
  static func start(of house: House.ID) -> String { "\(house)/" }

  /// The `Off` of a room. An activity that only turns things off, eg `Good Night`,
  /// is an Off too.
  var isOff: Bool { types.first == "off" }
  var isActivity: Bool { types.last == "activity" }
  /// What goes on and off by itself has a switch: a device, or a group of them.
  var hasSwitch: Bool { !isOff && !isActivity }

  /// How to push a key that shows on or off. What it shows can be old: the system
  /// asks for the state after a push on this device and after the app, and not
  /// when the thing goes on in another way. So a key that shows on never turns its
  /// thing on. And a key that shows off does what the tile does: who stands under
  /// the lights turns them off with one push.
  func turn(from isOn: Bool) -> Turn? { isOn && hasSwitch ? .off : nil }

  /// On the Lock Screen, a key is nothing but this picture. A type that a person
  /// has made has none, and then the type counts on which it builds.
  var picture: String {
    types.lazy.compactMap { Self.pictures[$0] }.first ?? Self.anyPicture
  }

  static let anyPicture = "square.grid.2x2.fill"
  static let pictures = [
    "activity": "play.fill",
    "off": "power",
    "light": "lightbulb.fill",
    "switch": "powerplug.fill",
    "blanket": "heat.waves",
    "heater": "heater.vertical.fill",
  ]
}

// MARK: What a person sees

extension Key.Now {
  /// A key is yellow while its thing is on, and while it is on its way there. An
  /// Off never is.
  var isLit: Bool { !key.isOff && (state == .on || state == .changing) }

  /// What is wrong, in words and as a picture: on the Lock Screen, a key has no
  /// words, and without a sign a silent house would look as if the lights had just
  /// gone off. Only a push has such an answer. The system can show it for hours, and
  /// at home a key with a sign on it is no key.
  var trouble: (words: String, picture: String)? {
    guard isAnswer, let state else { return nil }
    return switch state {
    case .failed: (state.words, "exclamationmark.triangle.fill")
    case .noAnswer: (state.words, "wifi.slash")
    case .on, .off, .changing: nil
    }
  }

  /// What a push has done. After an Off, the room itself shows it.
  var outcome: String? {
    guard isAnswer, let state else { return nil }
    return key.isOff && (state == .on || state == .off) ? nil : state.words
  }

  /// Why the key cannot simply show if its thing is on. This is for a place that always
  /// shows how the thing is now. So it is never old, also when nobody has pushed.
  var inPlaceOfSwitch: String? {
    switch state {
    case .changing, .failed, .noAnswer: state?.words
    case .on, .off, nil: nil
    }
  }
}

extension Key.State {
  /// In the words of the pages.
  var words: String {
    switch self {
    case .on: "On"
    case .off: "Off"
    case .changing: "One moment"
    case .failed: "Did not work"
    case .noAnswer: "Not answering"
    }
  }
}

// MARK: What a person chooses from

extension Key {
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Button"
  static let defaultQuery = KeyQuery()

  var displayRepresentation: DisplayRepresentation {
    .init(title: "\(name)", image: .init(systemName: picture))
  }
}

/// How a person finds a key in the settings of a widget or a control: all keys, room by
/// room, or those with a word in their own name or in that of the room.
struct KeyQuery: EntityStringQuery {
  func entities(for ids: [Key.ID]) async -> [Key] { await Keyring().known(ids) }

  func suggestedEntities() async -> IntentItemCollection<Key> { await entities(matching: "") }

  func entities(matching words: String) async -> IntentItemCollection<Key> {
    let rooms = await Keyring().rooms(with: words)
    return .init(sections: rooms.map { .init("\($0.name)", items: $0.keys.map(\.key)) })
  }
}
