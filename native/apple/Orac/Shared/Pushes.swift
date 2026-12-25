import Foundation

/// What the last pushes have done. A key of the Home Screen says it for a while,
/// because it does not show what is on: the Home Screen can show an old picture
/// for hours.
@MainActor
struct Pushes {
  struct Push: Codable, Equatable {
    let state: Key.State?
    let until: Date
  }

  var memory = UserDefaults.common
  private static let place = "pushes"

  /// An activity needs some seconds, and nobody tells the Home Screen that it is
  /// there.
  func keep(_ key: Key, _ state: Key.State?, at now: Date = .now) {
    var pushes = at(now)
    pushes[key.id] = Push(state: state, until: now + (state == .changing ? 10 : 60))
    memory.keep(pushes, as: Self.place)
  }

  /// The pushes that still count at this moment, by the id of their key.
  func at(_ now: Date) -> [Key.ID: Push] {
    let pushes: [Key.ID: Push] = memory.recall(Self.place) ?? [:]
    return pushes.filter { $0.value.until > now }
  }

  func forget(_ house: House.ID) {
    memory.keep(at(.now).filter { !$0.key.hasPrefix("\(house)/") }, as: Self.place)
  }
}
