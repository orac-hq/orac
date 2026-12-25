import XCTest

@testable import Orac

/// Tests on a phone whose person has opened houses, each with a made-up Orac on
/// this Mac.
@MainActor
class MadeUpHouseTests: XCTestCase {
  private(set) var memory = UserDefaults()
  private(set) lazy var houses = Houses(memory: memory)
  var ring: Keyring { Keyring(memory: memory) }

  override func setUp() async throws {
    let name = UUID().uuidString
    memory = try XCTUnwrap(UserDefaults(suiteName: name))
    addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
  }

  static let kitchen = """
    {"id": "home/kitchen", "name": "Kitchen", "keys": [
      {"id": "home/kitchen/lights", "name": "Lights", "is": ["group", "light"], "state": "on"},
      {"id": "home/kitchen/freezer", "name": "Freezer", "is": ["switch"], "state": "no_answer"}]}
    """
  static let den = """
    {"id": "home/den", "name": "The Den", "keys": [
      {"id": "home/den/watch-tv", "name": "Watch TV", "is": ["activity"], "state": "changing"},
      {"id": "home/den/off", "name": "Off", "is": ["off"], "state": "on"},
      {"id": "home/den/lamp", "name": "Lamp", "is": ["lava-lamp", "light"], "state": null}]}
    """

  /// An Orac on this Mac, whose house the person has opened.
  @discardableResult
  func opened(
    _ id: String, name: String = "Home", rooms: String = "[\(kitchen), \(den)]"
  ) async throws -> MadeUpOrac {
    let orac = try MadeUpOrac(house: id, name: name, rooms: rooms)
    addTeardownBlock { orac.stop() }
    let typed = try await orac.start()
    let address = try XCTUnwrap(Address(typed: typed))
    houses.opened(House(about: .init(id: id, name: name), address: address))
    return orac
  }

  func key(_ name: String) async throws -> Key {
    let keys = await ring.rooms().flatMap(\.keys).map(\.key)
    return try XCTUnwrap(keys.first { $0.name == name })
  }
}
