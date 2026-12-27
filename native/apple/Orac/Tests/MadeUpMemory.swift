import XCTest

extension XCTestCase {
  /// What an app remembers that nobody has used yet. Nothing of it stays after the test.
  func aMemory() throws -> UserDefaults {
    let name = UUID().uuidString
    addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
    return try XCTUnwrap(UserDefaults(suiteName: name))
  }
}
