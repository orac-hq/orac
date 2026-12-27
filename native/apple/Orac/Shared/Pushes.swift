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

  /// What these keys say from now on, and when that changes. A key says for a while what a
  /// push on it has done, and then it is only a name again.
  func timeline(of keys: [Key], from now: Date) -> [(date: Date, keys: [Key.Now])] {
    let ends = at(now).values.map(\.until)
    return Set([now] + ends).sorted().map { date in
      let pushes = at(date)
      return (date, keys.map { .init(key: $0, state: pushes[$0.id]?.state, isAnswer: true) })
    }
  }

  func forget(_ house: House.ID) {
    memory.keep(at(.now).filter { !$0.key.hasPrefix(Key.start(of: house)) }, as: Self.place)
  }
}
