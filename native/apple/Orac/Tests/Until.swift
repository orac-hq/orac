import XCTest

extension XCTestCase {
  @MainActor func until(_ what: String, _ isSo: () async throws -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(10)
    while try await !isSo() {
      guard ContinuousClock.now < end else { return XCTFail("10 seconds, and not yet: \(what)") }
      try await Task.sleep(for: .milliseconds(10))
    }
  }
}
