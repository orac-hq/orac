import XCTest

@testable import Orac

/// The app finds the way to a house that the person has opened before.
@MainActor
final class WayTests: MadeUpWayTests {
  func testTheLastHouseOpensAtOnceAndNobodyLooksForOne() async throws {
    let (home, office) = (try await place("home"), try await place("office"))
    for house in [office.house, home.house] { houses.opened(house) }
    let way = way(to: home, office, forPage: .seconds(60))
    way.wake()
    XCTAssertEqual(way.silence, .nothing)
    try await untilOpen(home.house, in: way)
    try await aWhile()
    XCTAssertFalse(nearby.isWatched)
    XCTAssertEqual(home.orac.asked, ["/app/house", "/"])
    XCTAssertEqual(office.orac.asked, [])
  }

  func testAHouseWithANewAddressOpensByItself() async throws {
    houses.opened(try await gone("home"))
    let home = try await place("home")
    let way = way(to: home)
    way.wake()
    try await until("the connection is down") { way.silence == .down }
    nearby.show(MadeUpComputer())
    try await untilOpen(home.house, in: way)
    XCTAssertEqual(houses.all, [home.house])
  }

  /// The network says nothing then: the computer has the same name as before.
  func testTheAppFindsAComputerThatHasMoved() async throws {
    houses.opened(try await gone("home"))
    let (home, computer) = (try await place("home"), MadeUpComputer("127.0.0.9"))
    nearby.show(computer)
    let way = way(to: home)
    way.wake()
    try await until("the connection is down") { way.silence == .down }
    computer.move(to: "127.0.0.1")
    try await untilOpen(home.house, in: way)
  }

  func testAPersonWhoComesBackReadsThatTheAppIsReconnecting() async throws {
    houses.opened(try await gone("home"))
    let way = way(beforeDown: .milliseconds(300))
    way.wake()
    try await until("the connection is down") { way.silence == .down }
    way.sleep()
    way.wake()
    XCTAssertEqual(way.silence, .nothing, "Most gaps are over before a person can read a word.")
    try await until("the app is reconnecting") { way.silence == .reconnecting }
  }

  func testAHouseThatAnswersAtItsOldAddressStaysThere() async throws {
    let home = try await place("home")
    home.orac.answer(.status(502))
    let name = try XCTUnwrap(Address(typed: "localhost:\(home.port)"))
    houses.opened(House(about: home.house.about, address: name))
    nearby.show(MadeUpComputer())
    let way = way(to: home)
    way.wake()
    try await until("the house has answered") { !way.found.isEmpty }
    try await aWhile()
    XCTAssertEqual(way.pages.address, name)
  }

  func testAHouseGetsItsNewNameWhileItIsOpen() async throws {
    let home = try await place("home")
    nearby.show(MadeUpComputer())
    let way = way(to: home)
    way.wake()
    try await untilOpen(home.house, in: way)
    try await way.pages.view.evaluateJavaScript(
      "say('ready', {house: {id: 'home', name: 'Ana’s House'}}); null")
    try await until("the list has the new name") { houses.all.map(\.name) == ["Ana’s House"] }
  }

  func testAPersonWhoComesToAnotherHouseGetsThatOne() async throws {
    let office = try await place("office", name: "Office")
    for house in [office.house, try await gone("home")] { houses.opened(house) }
    let way = way()
    way.wake()
    try await untilOpen(office.house, in: way)
    XCTAssertEqual(houses.all.map(\.id), ["office", "home"])
  }

  func testOfTwoOtherHousesTheLastOneOpens() async throws {
    let (cabin, office) = (try await place("cabin"), try await place("office"))
    for house in [cabin.house, office.house, try await gone("home")] { houses.opened(house) }
    let way = way()
    way.wake()
    try await untilOpen(office.house, in: way)
  }

  func testNobodyGetsAnotherHouseWhileTheyUseThisOne() async throws {
    let (home, office) = (try await place("home"), try await place("office"))
    for house in [office.house, home.house] { houses.opened(house) }
    let way = way(toArrive: .milliseconds(200))
    way.wake()
    try await untilOpen(home.house, in: way)
    try await aWhile()
    home.orac.stop()
    try await way.pages.view.evaluateJavaScript("say('lost'); null")
    try await until("the other house has answered") { way.found == [office.house] }
    try await aWhile()
    XCTAssertEqual(way.silence, .down)
    way.sleep()
    way.wake()
    try await untilOpen(office.house, in: way)
  }

  func testAHouseThatIsNewShowsItsNameAndOpensOnlyByHand() async throws {
    houses.opened(try await gone("home"))
    let friend = try await place("friend", name: "Ana’s House")
    nearby.show(MadeUpComputer())
    let way = way(to: friend)
    way.wake()
    try await until("the name is there") { way.strangers == [friend.house] }
    try await until("the connection is down") { way.silence == .down }
    try await aWhile()
    XCTAssertEqual(friend.orac.pages, [])
    way.choose(friend.house)
    try await untilOpen(friend.house, in: way)
  }

  /// Another Orac can have the address, in another network or after a new start.
  func testANewHouseAtTheOldAddressOpensOnlyByHand() async throws {
    let friend = try await place("friend", name: "Ana’s House")
    let about = try XCTUnwrap(House.About(["id": "home", "name": "Home"]))
    houses.opened(House(about: about, address: friend.house.address))
    let way = way()
    way.wake()
    try await until("the connection is down") { way.silence == .down }
    try await until("the name is there") { way.strangers == [friend.house] }
    try await aWhile()
    XCTAssertEqual(friend.orac.pages, [])
    way.choose(friend.house)
    try await untilOpen(friend.house, in: way)
    XCTAssertEqual(houses.all.map(\.id), ["friend", "home"])
  }

  func testOfTwoHousesWithOneAddressTheOneThatAnswersOpens() async throws {
    let office = try await place("office", name: "Office")
    houses.opened(office.house)
    let about = try XCTUnwrap(House.About(["id": "home", "name": "Home"]))
    houses.opened(House(about: about, address: office.house.address))
    let way = way()
    way.wake()
    try await untilOpen(office.house, in: way)
    XCTAssertEqual(houses.all.map(\.id), ["office", "home"])
  }

  // MARK: The houses that the app keeps

  func testTheAppKeepsTheHousesWithTheLastOneFirst() async throws {
    let (home, office) = (try await gone("home"), try await gone("office"))
    for house in [home, office, home] { houses.opened(house) }
    XCTAssertEqual(Houses(memory: memory).all, [home, office])
    houses.forget(home)
    XCTAssertEqual(Houses(memory: memory).all, [office])
  }

  func testANewOracAtTheSameAddressTakesThePlaceOfTheOldOne() async throws {
    let old = try await gone("old")
    houses.opened(old)
    let new = House(
      about: try XCTUnwrap(.init(["id": "new", "name": "Home"])), address: old.address)
    houses.opened(new)
    XCTAssertEqual(houses.all, [new])
  }

  func testAListThatTheAppCannotReadIsEmpty() {
    memory.set(Data("nonsense".utf8), forKey: "houses")
    XCTAssertEqual(houses.all, [])
  }
}
