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
  func gone(_ id: String, name: String = "Home") async throws -> House {
    let place = try await place(id, name: name)
    place.orac.stop()
    return place.house
  }

  /// A window that finds an Orac at the ports of these places.
  func way(
    to places: Place..., beforeWords: Duration = .seconds(60), beforeField: Duration = .seconds(60),
    toSettle: Duration = .milliseconds(100), betweenRounds: Duration = .milliseconds(100),
    toArrive: Duration = .seconds(60), beforeDown: Duration = .milliseconds(100)
  ) -> Way {
    let little = Duration.milliseconds(100)
    let pages = Pages(
      patience: .init(
        beforeWords: little, beforeDown: beforeDown, forAnswer: .seconds(10), afterNo: little),
      talk: Talk(ear: ear, memory: memory), store: stores.of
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
