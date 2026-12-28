import Foundation
import Observation

/// A house with an Orac in it: what this Orac says of itself, and where it has answered.
struct House: Codable, Hashable, Identifiable {
  /// What an Orac says of its house, on each page and to the app
  /// (`OracWeb.ThisHouse`). The id stays when the name or the address changes.
  struct About: Codable, Hashable {
    let id: String
    let name: String
  }

  let about: About
  let address: Address

  var id: String { about.id }
  var name: String { about.name }

  /// Somebody has installed Orac anew at the same place. A house with the same address and
  /// another name is a second one, in another network.
  func takesPlace(of old: House) -> Bool { (address, name) == (old.address, old.name) }
}

extension House.About {
  init?(_ said: Any?) {
    guard let said = said as? [String: Any], let id = said["id"] as? String,
      let name = said["name"] as? String
    else { return nil }
    self.init(id: id, name: name)
  }
}

/// The houses that a person has opened, the last one first. All windows of the app share
/// them, and so do the keys outside the app.
///
/// A house that leaves the list takes everything with it that this device has kept of it:
/// the trust of the house, its keys, and what its pages have kept (`Pages.forget`).
@MainActor @Observable
final class Houses {
  static let shared = Houses()

  private(set) var all: [House]
  /// What each window does when a house comes onto the list or leaves it. It gets those
  /// that have left it.
  @ObservationIgnored var whenChanged: [(Set<House.ID>) -> Void] = []
  @ObservationIgnored private let memory: UserDefaults

  init(memory: UserDefaults = .common) {
    self.memory = memory
    all = Self.kept(in: memory)
  }

  static func kept(in memory: UserDefaults) -> [House] { memory.recall("houses") ?? [] }

  func opened(_ house: House) {
    keep([house] + all.filter { $0.id != house.id && !house.takesPlace(of: $0) })
  }

  /// What a phone keeps that a house trusts.
  struct Trust: Codable, Equatable {
    /// The id that the phone has on the list of that house.
    let phone: String
    /// The half of its key that signs, as only this phone can use it.
    let key: Data
  }

  func trust(of house: House.ID) -> Trust? { memory.recall(Self.trust(house)) }

  func keep(_ trust: Trust, of house: House) {
    memory.keep(trust, as: Self.trust(house.id))
    opened(house)
  }

  private static func trust(_ house: House.ID) -> String { "trust.\(house)" }

  func forget(_ house: House) { keep(all.filter { $0.id != house.id }) }

  private func keep(_ houses: [House]) {
    guard houses != all else { return }
    let (before, now) = (Set(all.map(\.id)), Set(houses.map(\.id)))
    let gone = before.subtracting(now)
    all = houses
    memory.keep(houses, as: "houses")
    for house in gone {
      memory.removeObject(forKey: Self.trust(house))
      Keyring(memory: memory).forget(house)
    }
    if before != now { for tell in whenChanged { tell(gone) } }
    Keyring.showAgain()
  }
}
