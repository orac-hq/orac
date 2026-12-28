import XCTest

@testable import Orac

/// Tests of the way to a house, on a made-up network with made-up Oracs.
@MainActor
class MadeUpWayTests: MadeUpHouseTests {
  let nearby = MadeUpNearby()
  let ear = MadeUpEar()
  let stores = MadeUpStores()
  let questions = Questions()

  /// A house whose Orac is away.
  func gone(_ id: String) async throws -> House {
    let place = try await place(id)
    place.orac.stop()
    return place.house
  }

  /// A window that finds an Orac at the ports of these places. After `forPage`, a house
  /// is silent, and the window looks for it. On a busy Mac a page can take longer than
  /// that, so a test in which nobody shall look gives it more time.
  func way(
    to places: Place..., beforeWords: Duration = .seconds(60), beforeField: Duration = .seconds(60),
    toSettle: Duration = .milliseconds(100), betweenRounds: Duration = .milliseconds(100),
    toArrive: Duration = .seconds(60), forPage: Duration = .milliseconds(100),
    beforeDown: Duration = .milliseconds(100), line: URLSession = Door.calm
  ) -> Way {
    let pages = Pages(
      patience: .init(
        beforeWords: forPage, beforeReconnecting: .milliseconds(20), beforeDown: beforeDown,
        forAnswer: .seconds(10), afterNo: .milliseconds(100)),
      talk: Talk(ear: ear, memory: memory), line: line, store: stores.of
    ) { _ in }
    let way = Way(
      pages: pages, houses: houses, questions: questions, nearby: nearby, ports: places.map(\.port),
      patience: .init(
        beforeWords: beforeWords, beforeField: beforeField, toSettle: toSettle,
        betweenRounds: betweenRounds, toArrive: toArrive))
    addTeardownBlock { @MainActor in way.sleep() }
    return way
  }

  func untilOpen(_ house: House, in way: Way) async throws {
    try await until("\(house.id) is open") { way.silence == nil && way.house == house }
  }

  /// Several rounds of questions go by.
  func aWhile() async throws { try await Task.sleep(for: .milliseconds(800)) }
}
