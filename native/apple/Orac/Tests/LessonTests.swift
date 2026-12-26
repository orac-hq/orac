import XCTest

@testable import Orac

/// What a lesson leaves for the next start of the app. The test writes the files of
/// Apple's part.
final class LessonTests: XCTestCase {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private var lesson: Lesson { Lesson(folder: folder) }

  override func setUp() async throws {
    try await begin("Orac")
    try write("all sounds", to: "model")
    try write("one word", to: "words")
  }

  override func tearDown() async throws { try FileManager.default.removeItem(at: folder) }

  private func begin(_ text: String, at now: Date = .now) async throws {
    try await lesson.begin(at: now) { try Data(text.utf8).write(to: $0) }
  }

  private func write(_ content: String, to name: String) throws {
    try Data(content.utf8).write(to: folder.appending(path: name))
  }

  private func has(_ name: String) -> Bool {
    FileManager.default.fileExists(atPath: folder.appending(path: name).path)
  }

  func testTheFilesOfAGoodLessonStay() async throws {
    try lesson.end()
    try await begin("Orac")
    XCTAssertTrue(lesson.isThere)
  }

  func testAnotherTextBeginsAnew() async throws {
    try lesson.end()
    try await begin("Orac, please")
    XCTAssertFalse(has("model"))
    XCTAssertFalse(has("words"))
  }

  func testALessonWithABrokenFileBeginsAnew() async throws {
    try lesson.end()
    try write("all", to: "model")
    try await begin("Orac")
    XCTAssertFalse(has("model"))
  }

  func testALessonWithoutOneOfItsFilesBeginsAnew() async throws {
    try lesson.end()
    try FileManager.default.removeItem(at: folder.appending(path: "words"))
    XCTAssertFalse(lesson.isThere)
    try await begin("Orac")
    XCTAssertFalse(has("model"))
  }

  /// Eg the app has ended in the middle.
  func testAfterALessonThatWasNotGoodTheNextBeginsAnew() async throws {
    XCTAssertFalse(lesson.mustWait())
    try await begin("Orac")
    XCTAssertFalse(has("model"))
  }

  /// Else a lesson that ends the app would do so at each start.
  func testAfterTwoLessonsThatWereNotGoodTheNextWaitsForADay() async throws {
    let (start, hour) = (Date.now, 60.0 * 60)
    try lesson.end()
    try await begin("Orac", at: start)
    XCTAssertFalse(lesson.mustWait(at: start))
    try await lesson.begin(at: start + hour) { file in
      // It counts from its first moment on.
      XCTAssertTrue(lesson.mustWait(at: start + hour))
      try Data().write(to: file)
    }
    XCTAssertTrue(lesson.mustWait(at: start + 23 * hour))
    XCTAssertFalse(lesson.mustWait(at: start + 25 * hour))
  }

  func testAGoodLessonEndsTheWaiting() async throws {
    try await begin("Orac")
    XCTAssertTrue(lesson.mustWait())
    try write("all sounds", to: "model")
    try write("one word", to: "words")
    try lesson.end()
    XCTAssertFalse(lesson.mustWait())
  }
}
