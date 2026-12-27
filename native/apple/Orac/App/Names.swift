import Foundation

/// What a person calls a key when they speak, eg "Watch TV" or "Kitchen Lights".
/// Keys in several rooms can have the same name, and then Siri asks for the room.
struct Name: Hashable {
  /// The keys for which a person speaks in the same way.
  enum Kind: CaseIterable {
    /// "Watch TV"
    case activities
    /// "Turn on Kitchen Lights"
    case things
    /// "Turn off Kitchen Lights", and "Turn off Kitchen" for the whole room.
    case offs
  }

  let words: String
  /// Other words for the same.
  var also: [String] = []
  /// There is at least one.
  var keys: [Key]

  /// It has the ids of the keys, and not their names. So a shortcut that a person
  /// has made still works when a thing gets another name. No id has a space in it.
  var id: String { keys.map(\.id).joined(separator: " ") }

  /// No two of its keys are in one room.
  var isOneInARoom: Bool { Set(keys.map(\.room)).count == keys.count }

  /// Each of its keys, with the name of the room when that is enough.
  var choices: [Name] {
    keys.map { Name(words: isOneInARoom ? $0.room : $0.fullNames[0], keys: [$0]) }
  }

  /// The names for these keys. Keys that share a name also have one with their room.
  /// There are at most so many words, and the other words come last: first the best
  /// ones of each name.
  static func all(_ kind: Kind, of keys: [Key], most: Int = .max) -> [Name] {
    let keys = kind.of(keys)
    let sharing = Dictionary(grouping: keys, by: \.shortName.folded).filter { $1.count > 1 }
    let inFull = keys.filter { sharing[$0.shortName.folded] != nil }
    var names: [Name] = []
    var places: [String: Int] = [:]
    for (words, key) in keys.map({ ($0.shortName, $0) }) + inFull.map({ ($0.fullNames[0], $0) }) {
      if let place = places[words.folded] {
        if !names[place].keys.contains(key) { names[place].keys.append(key) }
      } else {
        places[words.folded] = names.count
        names.append(Name(words: words, keys: [key]))
      }
    }
    names = Array(names.prefix(most))
    let others = names.map { name in
      name.keys.count > 1 ? [] : name.keys[0].fullNames.filter { places[$0.folded] == nil }
    }
    var left = most - names.count
    for rank in 0..<(others.map(\.count).max() ?? 0) {
      for (place, words) in others.enumerated() where rank < words.count && left > 0 {
        names[place].also.append(words[rank])
        left -= 1
      }
    }
    return names
  }
}

extension Name.Kind {
  /// The first names count most, because Siri takes only so many. So a whole room
  /// comes before a group, and a group before a single thing.
  fileprivate func of(_ keys: [Key]) -> [Key] {
    let things = keys.filter(\.hasSwitch)
    let sorted = things.filter(\.isGroup) + things.filter { !$0.isGroup }
    return switch self {
    case .activities: keys.filter(\.isActivity)
    case .things: sorted
    case .offs: keys.filter(\.isWholeRoom) + sorted
    }
  }
}

extension Key {
  fileprivate var isGroup: Bool { types.contains("group") }

  /// The Off of a room is the room. "Good Night" is an Off too, and a person says
  /// its name.
  fileprivate var isWholeRoom: Bool { isOff && !isActivity }
  fileprivate var shortName: String { isWholeRoom ? room : name }

  /// The names with the room in them, the best one first.
  fileprivate var fullNames: [String] {
    let rooms = room.folded.hasPrefix("the ") ? [room] : [room, "the \(room)"]
    let there = rooms.map { "\(isWholeRoom ? "Everything" : name) in \($0)" }
    guard hasSwitch else { return there }
    return [name.folded.hasPrefix(room.folded) ? name : "\(room) \(name)"] + there
  }
}

extension String {
  /// Nobody hears a capital.
  fileprivate var folded: String { lowercased() }
}

// MARK: The names of a house

extension Keyring {
  /// What a person can say in the house that they opened last. The house gets one
  /// question for all these kinds.
  func names(_ kinds: [Name.Kind]) async -> [[Name]] {
    let keys = await keysOfTheLastHouse()
    return kinds.map { Name.all($0, of: keys, most: Phrases.mostNames) }
  }

  func names(_ kind: Name.Kind) async -> [Name] { await names([kind])[0] }

  /// The names in a shortcut that a person has made. The system asks for them also
  /// far from home, so this asks no house. Keys that had one name then can have two
  /// by now, and the shortcut still means all of them.
  func names(_ kind: Name.Kind, with ids: [String]) -> [Name] {
    ids.compactMap { id in
      let keys = known(id.split(separator: " ").map(String.init))
      guard let first = keys.first else { return nil }
      let name = Name.all(kind, of: remembered(first.house)).first { $0.id == id }
      return name ?? Name(words: first.shortName, keys: keys)
    }
  }
}
