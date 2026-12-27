import XCTest

@testable import Orac

extension UserDefaults {
  /// The person has said that their words may go to Claude.
  func allowClaude() { for key in [Talk.yes, Talk.hasAllowed] { set(true, forKey: key) } }
}

extension XCTestCase {
  /// What an app remembers that nobody has used yet. Nothing of it stays after the test.
  func aMemory() throws -> UserDefaults {
    let name = UUID().uuidString
    addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
    return try XCTUnwrap(UserDefaults(suiteName: name))
  }
}
