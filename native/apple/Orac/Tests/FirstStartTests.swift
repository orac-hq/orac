import XCTest

@testable import Orac

/// A person opens the app, and it does not know any house yet.
@MainActor
final class FirstStartTests: MadeUpWayTests {
  func testTheFirstStartOpensTheHouseThatAnswers() async throws {
    let home = try await place("home")
    nearby.show(MadeUpComputer())
    let way = way(to: home)
    way.wake()
    XCTAssertEqual(way.silence, .starting)
    try await until("the app opens the house") { way.house == home.house }
    XCTAssertEqual(way.silence, .starting)
    try await untilOpen(home.house, in: way)
    XCTAssertEqual(houses.all, [home.house])
  }

  func testAFirstStartThatTakesLongerSaysThatTheAppLooks() async throws {
    let way = way(beforeWords: .milliseconds(100), beforeField: .milliseconds(400))
    way.wake()
    var seen = [way.silence]
    try await until("the field is there") {
      if seen.last != way.silence { seen.append(way.silence) }
      return way.silence == .which(.notFound)
    }
    XCTAssertEqual(seen, [.starting, .looking, .which(.notFound)])
    XCTAssertEqual(way.silence?.words, "Looking for Orac…")
  }

  /// Eg on a computer that has a lot to do.
  func testTheWordsStayUntilTheFirstPageIsThere() async throws {
    let home = try await place("home")
    home.orac.answer("/", .nothing)
    nearby.show(MadeUpComputer())
    let way = way(to: home, beforeWords: .zero, beforeField: .zero, beforeDown: .seconds(60))
    way.wake()
    try await until("the app opens the house") { way.house == home.house }
    try await aWhile()
    XCTAssertEqual(way.silence, .looking)
  }

  /// The computers at home show themselves one after the other.
  func testTheAppWaitsAMomentForTheSecondHouse() async throws {
    let (home, office) = (try await place("home"), try await place("office"))
    office.orac.answer("/app/house", .status(404))
    nearby.show(MadeUpComputer())
    let way = way(to: home, office, toSettle: .milliseconds(800), betweenRounds: .seconds(60))
    way.wake()
    try await until("the first house has answered") { home.orac.asked == ["/app/house"] }
    office.orac.answer("/app/house", .json(#"{"id": "office", "name": "Home"}"#))
    nearby.show(MadeUpComputer(), MadeUpComputer())
    try await until("the app asks") { way.silence == .which(nil) }
    XCTAssertEqual(way.strangers, [home.house, office.house])
  }

  func testTheAppWaitsAMomentForAComputerThatIsSlow() async throws {
    let (home, friend) = (try await place("home"), try await place("friend"))
    houses.opened(home.house)
    nearby.show(MadeUpComputer(after: .milliseconds(200)))
    let way = way(to: friend, toSettle: .milliseconds(800), betweenRounds: .seconds(60))
    way.showList()
    way.wake()
    try await until("the new house is in the list") { way.strangers == [friend.house] }
  }

  func testAComputerThatIsNewGetsAQuestionSoon() async throws {
    let home = try await place("home")
    let way = way(to: home, betweenRounds: .seconds(60))
    way.wake()
    try await aWhile()
    nearby.show(MadeUpComputer())
    try await untilOpen(home.house, in: way)
  }

  func testAComputerThatHasGoneHoldsUpNobody() async throws {
    let home = try await place("home")
    nearby.show(MadeUpComputer(after: .seconds(60)), MadeUpComputer())
    let way = way(to: home)
    way.wake()
    try await untilOpen(home.house, in: way)
  }

  /// On Wi-Fi, the question for a number can get lost. Then it comes late.
  func testTheAppWaitsForANumberThatComesLate() async throws {
    let home = try await place("home")
    nearby.show(MadeUpComputer(after: .milliseconds(500)))
    let way = way(to: home, betweenRounds: .seconds(60))
    way.wake()
    try await untilOpen(home.house, in: way)
  }

  func testNothingReconnectsBeforeTheFirstPage() async throws {
    let home = try await place("home")
    home.orac.answer(.nothing)
    nearby.show(MadeUpComputer())
    let way = way(to: home, beforeDown: .milliseconds(400))
    way.wake()
    var seen: [Silence?] = []
    try await until("the connection is down") {
      seen.append(way.silence)
      return way.silence == .down
    }
    XCTAssertTrue(seen.dropLast().allSatisfy { $0 == .starting })
  }

  func testTheFirstStartShowsBothNamesWhenTwoHousesAnswer() async throws {
    let (home, office) = (try await place("home"), try await place("office", name: "Office"))
    nearby.show(MadeUpComputer())
    let way = way(to: home, office)
    way.wake()
    try await until("the app asks") { way.silence == .which(nil) }
    XCTAssertEqual(way.strangers, [home.house, office.house])
    way.choose(office.house)
    try await untilOpen(office.house, in: way)
    XCTAssertEqual(houses.all, [office.house])
  }

  func testTheFieldComesWhenTheAppFindsNothingAndTheHouseStillOpensByItself() async throws {
    let home = try await place("home")
    let way = way(to: home, beforeField: .milliseconds(200))
    way.wake()
    XCTAssertEqual(way.silence, .starting)
    try await until("the field is there") { way.silence == .which(.notFound) }
    nearby.show(MadeUpComputer())
    try await untilOpen(home.house, in: way)
  }

  func testNobodyWaitsForTheFieldWhileAppleAsks() async throws {
    let way = way(beforeWords: .milliseconds(100), beforeField: .milliseconds(400))
    nearby.allow(false)
    way.wake()
    way.pause()
    try await aWhile()
    XCTAssertEqual(way.silence, .starting)
    way.wake()
    var seen: [Silence?] = []
    try await until("the app says why") {
      seen.append(way.silence)
      return way.silence == .which(.notAllowed)
    }
    XCTAssertTrue(seen.dropLast().allSatisfy { $0 == .starting })
    nearby.allow(true)
    try await until("the reason has gone") { way.silence == .which(.notFound) }
  }

  /// Apple's question takes the app out of front, and the answer brings it back.
  func testTheAppLooksAnewAfterApplesQuestion() async throws {
    let way = way()
    nearby.allow(false)
    way.wake()
    try await until("the app looks") { nearby.looks == 1 }
    try await aWhile()
    way.pause()
    way.wake()
    try await until("the app looks anew") { nearby.looks == 2 }
    try await aWhile()
    XCTAssertTrue(nearby.isWatched)
  }

  /// A Mac says up to three times at the start that the window is there.
  func testASearchGoesOnWhenTheAppComesToTheFront() async throws {
    let (home, computer) = (try await place("home"), MadeUpComputer(after: .milliseconds(800)))
    nearby.show(computer)
    let way = way(to: home, betweenRounds: .seconds(60), forPage: .seconds(60))
    way.wake()
    try await until("the app asks for the number") { computer.asked > 0 }
    way.wake()
    try await untilOpen(home.house, in: way)
    XCTAssertEqual(computer.asked, 1)
    XCTAssertEqual(nearby.looks, 1)
  }

  func testAClosedOracOpensByItselfAsSoonAsSomebodyLetsPhonesIn() async throws {
    let home = try await place("home")
    home.orac.answer("/app/house", .status(404))
    nearby.show(MadeUpComputer())
    let way = way(to: home, beforeField: .milliseconds(200))
    way.wake()
    try await until("the app names the key") { way.silence == .which(.closed) }
    home.orac.answer("/app/house", .json(#"{"id": "home", "name": "Home"}"#))
    try await untilOpen(home.house, in: way)
  }

  func testEachSearchBeginsAnew() async throws {
    let home = try await place("home")
    home.orac.answer("/app/house", .status(404))
    nearby.show(MadeUpComputer())
    let way = way(to: home, beforeField: .zero)
    way.wake()
    try await until("the app names the key") { way.silence == .which(.closed) }
    // The person goes to a place with no Home Assistant.
    way.sleep()
    nearby.show()
    way.wake()
    XCTAssertEqual(way.silence, .which(.notFound))
    try await aWhile()
    XCTAssertEqual(way.silence, .which(.notFound))
  }
}
