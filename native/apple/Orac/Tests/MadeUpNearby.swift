import Foundation
import Synchronization

@testable import Orac

/// A home network that a test makes up. The real one would bring Apple's
/// question onto the screen of this Mac.
final class MadeUpNearby: Nearby {
  private struct State {
    var computers: [any Computer] = []
    var isAllowed = true
    var eyes: [UUID: AsyncStream<Sight>.Continuation] = [:]
    var looks = 0
  }

  private let state = Mutex(State())

  var isWatched: Bool { state.withLock { !$0.eyes.isEmpty } }
  /// How often the app has begun to look.
  var looks: Int { state.withLock { $0.looks } }

  func show(_ computers: any Computer...) {
    state.withLock { state in
      state.computers = computers
      for eye in state.eyes.values { eye.yield(.computers(computers)) }
    }
  }

  func allow(_ isAllowed: Bool) {
    state.withLock { state in
      state.isAllowed = isAllowed
      for eye in state.eyes.values { eye.yield(.isAllowed(isAllowed)) }
    }
  }

  /// The search ends, as a real one can when the system starts its part anew.
  func end() { for eye in state.withLock({ Array($0.eyes.values) }) { eye.finish() } }

  func look() -> AsyncStream<Sight> {
    let (sights, eye) = AsyncStream.makeStream(of: Sight.self)
    let id = UUID()
    eye.onTermination = { [weak self] _ in
      self?.state.withLock { $0.eyes[id] = nil }
    }
    state.withLock { state in
      state.eyes[id] = eye
      state.looks += 1
      eye.yield(.isAllowed(state.isAllowed))
      if !state.computers.isEmpty { eye.yield(.computers(state.computers)) }
    }
    return sights
  }
}

/// A computer of that network. It says its number after a while.
final class MadeUpComputer: Computer {
  private let state: Mutex<(number: String, asked: Int)>
  private let time: Duration

  init(_ number: String = "127.0.0.1", after time: Duration = .zero) {
    state = Mutex((number, 0))
    self.time = time
  }

  /// How often the app has asked for the number.
  var asked: Int { state.withLock { $0.asked } }

  func move(to number: String) { state.withLock { $0.number = number } }

  func number() async -> String? {
    state.withLock { $0.asked += 1 }
    guard (try? await Task.sleep(for: time)) != nil else { return nil }
    return state.withLock { $0.number }
  }
}
