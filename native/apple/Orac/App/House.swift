import Foundation
import OSLog
import Observation

/// A house with an Orac in it.
struct House: Codable, Hashable, Identifiable {
  /// What an Orac says of its house, on each page and to the app
  /// (`OracWeb.ThisHouse`). The id stays when the name or the address changes.
  struct About: Codable, Hashable {
    let id: String
    let name: String

    init?(_ said: Any?) {
      guard let said = said as? [String: Any], let id = said["id"] as? String,
        let name = said["name"] as? String
      else { return nil }
      (self.id, self.name) = (id, name)
    }
  }

  let about: About
  let address: Address

  var id: String { about.id }
  var name: String { about.name }
}

/// The houses that a person has opened, the last one first. All windows of the
/// app share them.
@MainActor @Observable
final class Houses {
  static let shared = Houses()

  private(set) var all: [House]
  @ObservationIgnored private let memory: UserDefaults
  private static let key = "houses"

  init(memory: UserDefaults = .standard) {
    self.memory = memory
    all = Self.read(memory)
  }

  /// One address belongs to one house. So when somebody installs Orac anew, the
  /// new house takes the place of the old one.
  func opened(_ house: House) {
    keep([house] + all.filter { $0.id != house.id && $0.address != house.address })
  }

  func forget(_ house: House) { keep(all.filter { $0.id != house.id }) }

  private func keep(_ houses: [House]) {
    guard houses != all else { return }
    all = houses
    do { memory.set(try JSONEncoder().encode(houses), forKey: Self.key) } catch {
      Logger().error("The app cannot keep the houses: \(error)")
    }
  }

  private static func read(_ memory: UserDefaults) -> [House] {
    guard let data = memory.data(forKey: key) else { return [] }
    do { return try JSONDecoder().decode([House].self, from: data) } catch {
      Logger().error("The app cannot read the houses that it has kept: \(error)")
      return []
    }
  }
}
