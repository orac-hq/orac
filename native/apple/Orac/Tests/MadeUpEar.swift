import Foundation
import Synchronization

@testable import Orac

/// An ear that hears what a test says. When somebody stops it, one more word
/// still comes, as it can with a real one.
final class MadeUpEar: Ear {
  let canListen: Bool
  private let trouble: Trouble?
  private let startsAfter: Duration
  private let endsAfter: Duration
  private let state = Mutex((asked: [[String]](), now: 0, mostAtOnce: 0, lessons: [Int]()))
  private let said: AsyncStream<String>
  private let mouth: AsyncStream<String>.Continuation

  /// `startsAfter` is how long the person looks at Apple's question about the
  /// microphone, and `endsAfter` is how long it takes to give that back.
  init(
    canListen: Bool = true, trouble: Trouble? = nil, startsAfter: Duration = .zero,
    endsAfter: Duration = .zero
  ) {
    (self.canListen, self.trouble) = (canListen, trouble)
    (self.startsAfter, self.endsAfter) = (startsAfter, endsAfter)
    (said, mouth) = AsyncStream.makeStream()
  }

  func say(_ words: String) { mouth.yield(words) }
  func end() { mouth.finish() }

  /// The names that each listening got.
  var asked: [[String]] { state.withLock { $0.asked } }
  var isListening: Bool { state.withLock { $0.now > 0 } }
  var mostAtOnce: Int { state.withLock { $0.mostAtOnce } }
  /// For each lesson, how many talks were over when it began.
  var lessons: [Int] { state.withLock { $0.lessons } }

  func learn() async { state.withLock { $0.lessons.append($0.asked.count - $0.now) } }

  func listen(for names: [String], heard: @MainActor @Sendable (String) -> Void) async throws {
    state.withLock {
      $0.asked.append(names)
      $0.now += 1
      $0.mostAtOnce = max($0.mostAtOnce, $0.now)
    }
    defer { state.withLock { $0.now -= 1 } }
    try await Task.sleep(for: startsAfter)
    if let trouble { throw trouble }
    await heard("")
    for await words in said { await heard(words) }
    if Task.isCancelled { await heard("too late") }
    // This task cannot sleep any more when somebody has stopped it. Another one can.
    _ = await Task { [endsAfter] in try? await Task.sleep(for: endsAfter) }.value
  }
}
