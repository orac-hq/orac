import XCTest

extension XCTestCase {
  /// It ends the test when that does not come. What follows would only fail too.
  @MainActor func until(_ what: String, _ isSo: () async throws -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(10)
    while try await !isSo() {
      guard ContinuousClock.now < end else { throw TooLate(what: what) }
      try await Task.sleep(for: .milliseconds(10))
    }
  }
}

private struct TooLate: LocalizedError {
  let what: String
  var errorDescription: String? { "10 seconds, and not yet: \(what)" }
}
