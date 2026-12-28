import Foundation
import WidgetKit

/// The keys of all houses that a person has opened. It asks the houses, and it
/// remembers their keys for the time when nobody answers.
@MainActor
struct Keyring {
  var memory = UserDefaults.common
  /// A person looks at the keys all the time, as on a Mac. So it waits only a
  /// second for a house, and it asks a silent one again each time.
  var isInSight = false

  /// The rooms with their keys, as a person chooses from them. `words` is what
  /// the person has typed to find one.
  func rooms(with words: String = "") async -> [Key.Room] {
    let rooms = await rooms { _ in true }
    if words.isEmpty { return rooms }
    return rooms.compactMap { room in
      if room.name.localizedStandardContains(words) { return room }
      let keys = room.keys.filter { $0.key.name.localizedStandardContains(words) }
      return keys.isEmpty ? nil : .init(id: room.id, name: room.name, keys: keys)
    }
  }

  /// The rooms of all houses, but it asks only some of the houses how they are.
  func rooms(asking isAsked: (House) -> Bool) async -> [Key.Room] {
    let houses = Houses.kept(in: memory)
    var rooms: [Key.Room] = []
    for house in houses {
      let here = isAsked(house) ? await look(at: house) : nil
      rooms += (here ?? remembered(house)).map { room in
        let name = houses.count == 1 ? room.name : "\(room.name), \(house.name)"
        return .init(id: room.id, name: name, keys: room.keys, isRemembered: room.isRemembered)
      }
    }
    return rooms
  }

  /// The keys with these ids. The system asks for them each time that it shows
  /// them, also far from home. A key that is not here would lose its setting. So
  /// this asks no house, and it still knows a key that its house has no more.
  func known(_ ids: [Key.ID]) -> [Key] {
    let keys = Houses.kept(in: memory).flatMap { remembered($0.id) }
    return ids.compactMap { id in keys.first { $0.id == id } }
  }

  /// The first keys of a room, for a person who has not chosen any yet. It is a
  /// room with an activity, if there is one, in the house that they opened last.
  func usual(_ count: Int) async -> [Key] {
    Self.usual(await roomsOfTheLastHouse())?.keys.prefix(count).map(\.key) ?? []
  }

  func keysOfTheLastHouse() async -> [Key] {
    await roomsOfTheLastHouse().flatMap(\.keys).map(\.key)
  }

  /// The house that a person has opened last.
  var last: House? { Houses.kept(in: memory).first }

  private func roomsOfTheLastHouse() async -> [Key.Room] {
    guard let house = last else { return [] }
    return await rooms { $0.id == house.id }.filter { $0.id.house == house.id }
  }

  static func usual(_ rooms: [Key.Room]) -> Key.Room? {
    let last = rooms.prefix { $0.id.house == rooms.first?.id.house }
    return last.first { $0.keys.contains { $0.key.isActivity } } ?? last.first
  }

  func now(_ key: Key) async -> Key.Now {
    let isAnswer = Pushes(memory: memory).at(.now)[key.id] != nil
    var now = Key.Now(key: key, state: .noAnswer, isAnswer: isAnswer)
    if let house = house(of: key), let rooms = await look(at: house),
      let there = rooms.lazy.flatMap(\.keys).first(where: { $0.key.id == key.id })
    {
      now = .init(key: there.key, state: there.state, isAnswer: isAnswer)
    }
    return now
  }

  func push(_ key: Key, _ turn: Key.Turn?) async -> Door.Answer {
    await ask(key) { try await Door.push(key, turn, at: $0) } ?? .done(.noAnswer)
  }

  /// Asks the house of this key.
  func ask<Answer>(_ key: Key, _ question: (Address) async throws -> Answer?) async -> Answer? {
    guard let house = house(of: key) else { return nil }
    return await ask(house) { try await question(house.address) }
  }

  /// There is no answer when nobody is there, and also when the house says No. But a house
  /// that says No is not silent.
  func ask<Answer>(_ house: House, _ question: () async throws -> Answer?) async -> Answer? {
    do {
      let answer = try await question()
      memory.removeObject(forKey: Self.silence(house.id))
      return answer
    } catch {
      noteSilence(of: house)
      return nil
    }
  }

  /// Who stops the question does not know if the house is there.
  private func noteSilence(of house: House) {
    if !Task.isCancelled { memory.set(Date.now, forKey: Self.silence(house.id)) }
  }

  /// The room that a person has chosen for the menu bar of their Mac.
  var chosen: Key.Room.ID? { memory.recall(Self.choice) }

  func choose(_ room: Key.Room.ID) { memory.keep(room, as: Self.choice) }

  func forget(_ house: House.ID) {
    for name in [Self.place(house), Self.silence(house)] { memory.removeObject(forKey: name) }
    if chosen?.house == house { memory.removeObject(forKey: Self.choice) }
    Pushes(memory: memory).forget(house)
  }

  /// The system asks each key that a person sees for its state once more.
  static func showAgain() {
    #if os(iOS)
      ControlCenter.shared.reloadAllControls()
      WidgetCenter.shared.reloadAllTimelines()
    #endif
  }

  private func house(of key: Key) -> House? {
    Houses.kept(in: memory).first { $0.id == key.house }
  }

  private func remembered(_ house: House) -> [Key.Room] {
    let keys = remembered(house.id)
    let paths = keys.map(\.roomPath).reduce(into: [String]()) {
      if !$0.contains($1) { $0.append($1) }
    }
    return paths.map { path in
      let keys = keys.filter { $0.roomPath == path }
      return .init(
        id: .init(house: house.id, path: path), name: keys[0].room,
        keys: keys.map { Key.Now(key: $0, state: nil) }, isRemembered: true)
    }
  }

  /// The system asks for one key after the other. So when nobody has just
  /// answered, the next ones do not wait again.
  private func look(at house: House) async -> [Key.Room]? {
    let silent = memory.object(forKey: Self.silence(house.id)) as? Date
    if !isInSight, let silent, silent > .now - 5 { return nil }
    let line = isInSight ? Door.quick : Door.calm
    guard let there = await Door.look(for: house.id, at: house.address, by: line) else {
      noteSilence(of: house)
      return nil
    }
    remember(there.rooms.flatMap(\.keys).map(\.key), of: house.id)
    return there.rooms
  }

  func remembered(_ house: House.ID) -> [Key] { memory.recall(Self.place(house)) ?? [] }

  private func remember(_ keys: [Key], of house: House.ID) {
    let before = remembered(house)
    let ids = Set(keys.map(\.id))
    let all = keys + before.filter { !ids.contains($0.id) }
    if all != before { memory.keep(all, as: Self.place(house)) }
  }

  private static let choice = "menu bar"
  private static func place(_ house: House.ID) -> String { "keys.\(house)" }
  private static func silence(_ house: House.ID) -> String { "silence.\(house)" }
}
