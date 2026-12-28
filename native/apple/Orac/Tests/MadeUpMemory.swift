import XCTest

@testable import Orac

extension UserDefaults {
  /// The person has said that their words may go to Claude.
  func allowClaude() { for key in [Talk.yes, Talk.hasAllowed] { set(true, forKey: key) } }
}

extension XCTestCase {
  /// What an app remembers that nobody has used yet. It has a folder of its own, which goes
  /// with the test. Among the settings of the app, the system would write an empty file for it
  /// some seconds after the test.
  func aMemory() throws -> UserDefaults {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try FileManager.default.removeItem(at: folder) }
    return try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "memory").path))
  }
}
