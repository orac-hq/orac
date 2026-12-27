import XCTest

@testable import Orac

/// The app looks for houses on the network.
@MainActor
final class SearchTests: MadeUpWayTests {
  func testTheAppLooksOnlyWhileAPersonNeedsAHouse() async throws {
    let home = try await place("home")
    let way = way(to: home)
    way.wake()
    try await until("the app looks") { nearby.isWatched }
    way.sleep()
    try await until("the app looks no more") { !nearby.isWatched }
    way.wake()
    try await until("the app looks again") { nearby.isWatched }
    nearby.show(MadeUpComputer())
    try await untilOpen(home.house, in: way)
    try await until("the app looks no more") { !nearby.isWatched }
    let asked = home.orac.asked
    try await aWhile()
    XCTAssertEqual(home.orac.asked, asked)
  }

  func testASearchThatTheSystemEndsBeginsAnewByItself() async throws {
    let way = way()
    way.wake()
    try await until("the app looks") { nearby.looks == 1 }
    nearby.end()
    try await until("the app looks anew") { nearby.looks == 2 }
    XCTAssertTrue(nearby.isWatched)
  }

  func testThePageEndsTheQuestionsAlsoAfterTheSystemHasEndedASearch() async throws {
    let (home, computer) = (try await place("home"), MadeUpComputer(after: .milliseconds(300)))
    nearby.show(computer)
    let way = way(to: home)
    way.wake()
    try await until("the app asks for the number") { computer.asked > 0 }
    nearby.end()
    try await untilOpen(home.house, in: way)
    let asked = computer.asked
    try await aWhile()
    XCTAssertEqual(computer.asked, asked)
  }

  func testAComputerThatShowsItselfTooLateIsNotAsked() async throws {
    let (way, computer) = (way(), MadeUpComputer())
    way.wake()
    try await until("the app looks") { nearby.isWatched }
    try await aWhile()
    nearby.show(computer)
    way.sleep()
    try await aWhile()
    XCTAssertEqual(computer.asked, 0)
  }

  func testAnAnswerThatComesTooLateDoesNotCount() async throws {
    let (home, slow) = (try await place("home"), try await place("slow"))
    slow.orac.answer("/app/house", .nothing)
    for house in [slow.house, home.house] { houses.opened(house) }
    let way = way()
    way.wake()
    try await untilOpen(home.house, in: way)
    let asked = home.orac.asked.count
    way.showList()
    try await until("the app asks") { home.orac.asked.count > asked }
    way.choose(home.house)
    try await aWhile()
    XCTAssertEqual(way.found, [])
  }

  func testAnAnswerFromAnotherPlaceIsNoHouse() async throws {
    let (home, other) = (try await place("home"), try await place("other"))
    let there = try XCTUnwrap(URL(string: "/app/house", relativeTo: other.house.address.url))
    home.orac.answer("/app/house", .moved(to: there.absoluteString))
    let answers = await answers(at: home.house.address)
    XCTAssertEqual(answers, [])
  }

  func testAHouseThatAnswersTwiceCountsOnce() async throws {
    let home = try await place("home")
    let name = try XCTUnwrap(Address(typed: "localhost:\(home.port)"))
    let answers = await answers(at: name, home.house.address)
    XCTAssertEqual(answers, [House(about: home.house.about, address: name)])
  }

  /// Else the system finds nothing, and says nothing.
  func testTheSystemLetsTheAppLookForHomeAssistant() {
    let names = Bundle.main.object(forInfoDictionaryKey: "NSBonjourServices") as? [String]
    XCTAssertEqual(names, [HomeNetwork.service])
  }

  private func answers(at addresses: Address...) async -> [House] {
    await House.round(at: addresses, beside: [], ports: [], toSettle: .zero).houses
  }
}
