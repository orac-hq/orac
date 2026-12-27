import XCTest

@testable import Orac

@MainActor
final class LaterTests: XCTestCase {
  private var isDone = false

  func testItComesAfterTheTime() async throws {
    let (began, time) = (ContinuousClock.now, Duration.milliseconds(50))
    let task = Task.later(time) { self.isDone = true }
    XCTAssertFalse(isDone)
    try await task.value
    XCTAssertTrue(isDone)
    XCTAssertGreaterThanOrEqual(began.duration(to: .now), time)
  }

  /// The page can say that it is there at the very moment when the app would say
  /// that it is reconnecting.
  func testACancelAtTheLastMomentCounts() async throws {
    let task = Task.later(.milliseconds(100)) { self.isDone = true }
    // It begins now, and its time ends while the app is busy.
    try await Task.sleep(for: .milliseconds(20))
    beBusy()
    task.cancel()
    _ = await task.result
    XCTAssertFalse(isDone)
  }

  private func beBusy() { Thread.sleep(forTimeInterval: 0.3) }
}
