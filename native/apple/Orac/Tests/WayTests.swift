import SwiftUI
import WebKit
import XCTest

@testable import Orac

/// The app finds the house, on a made-up network with made-up Oracs.
@MainActor
final class WayTests: XCTestCase {
  private let nearby = MadeUpNearby()
  private let ear = MadeUpEar()
  private let stores = MadeUpStores()
  private var memory = UserDefaults()
  private lazy var houses = Houses(memory: memory)
  private let questions = Questions()

  override func setUp() async throws {
    let name = UUID().uuidString
    memory = try XCTUnwrap(UserDefaults(suiteName: name))
    addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
  }

  /// A house whose Orac is away.
  private func gone(_ id: String, name: String = "Home") async throws -> House {
    let place = try await place(id, name: name)
    place.orac.stop()
    return place.house
  }

  /// A window that finds an Orac at the ports of these places.
  private func way(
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

  private func untilOpen(_ house: House, in way: Way) async throws {
    try await until("\(house.id) is open") { way.silence == nil && way.house == house }
  }

  /// Several rounds of questions go by.
  private func aWhile() async throws { try await Task.sleep(for: .milliseconds(800)) }

  private func link(to house: House) throws -> TrustLink {
    let link = "com.geodica.orac.test://trust?house=\(house.id)&code=secret"
    return try XCTUnwrap(TrustLink(try XCTUnwrap(URL(string: link))))
  }

  // MARK: The first start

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
    let way = way(to: home, betweenRounds: .seconds(60))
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

  // MARK: A house that the person has opened before

  func testTheLastHouseOpensAtOnceAndNobodyLooksForOne() async throws {
    let (home, office) = (try await place("home"), try await place("office"))
    for house in [office.house, home.house] { houses.opened(house) }
    let way = way(to: home, office)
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
    let way = way()
    way.wake()
    try await until("the connection is down") { way.silence == .down }
    way.sleep()
    way.wake()
    XCTAssertEqual(way.silence, .reconnecting)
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

  // MARK: The list

  func testAPushOnTheNameOfTheHouseShowsTheOther() async throws {
    let (home, office) = (try await place("home"), try await place("office"))
    for house in [office.house, home.house] { houses.opened(house) }
    let way = way()
    way.wake()
    try await untilOpen(home.house, in: way)
    try await way.pages.view.evaluateJavaScript("say('houses'); null")
    try await until("the list is there") { way.silence == .which(nil) }
    XCTAssertEqual(way.houses.all, [home.house, office.house])
    way.choose(office.house)
    try await untilOpen(office.house, in: way)
  }

  func testTheOpenHouseIsStillThereBehindTheList() async throws {
    let home = try await place("home")
    houses.opened(home.house)
    let way = way()
    way.wake()
    try await untilOpen(home.house, in: way)
    way.showList()
    XCTAssertEqual(way.silence, .which(nil))
    way.choose(home.house)
    XCTAssertNil(way.silence)
    XCTAssertEqual(home.orac.pages, ["/"])
  }

  func testVoiceOverReadsTheListAndNotThePageBehindIt() async throws {
    setVoiceOver(true)
    defer { setVoiceOver(false) }
    let home = try await place("home")
    houses.opened(home.house)
    let way = way()
    let window = NSHostingView(rootView: HouseView(way: way))
    window.frame = NSRect(x: 0, y: 0, width: 400, height: 800)
    way.wake()
    try await untilOpen(home.house, in: way)
    for isChoosing in [false, true] {
      if isChoosing { way.showList() }
      try await until("VoiceOver reads what is in front") {
        window.layoutSubtreeIfNeeded()
        let read = read(window)
        let field = read.contains { $0.accessibilityLabel?() == "Address of Orac" }
        let page = read.contains { $0 === way.pages.view }
        return (field, page) == (isChoosing, !isChoosing)
      }
    }
  }

  func testNothingOpensByItselfWhileAPersonChooses() async throws {
    let office = try await place("office")
    for house in [office.house, try await gone("home")] { houses.opened(house) }
    let way = way()
    way.showList()
    way.wake()
    try await until("the other house has answered") { way.found == [office.house] }
    try await aWhile()
    XCTAssertEqual(way.silence, .which(nil))
    XCTAssertEqual(way.house?.id, "home")
  }

  func testAPersonChoosesAHouseAndGetsItAtItsNewAddress() async throws {
    let home = try await place("home")
    houses.opened(try await gone("home"))
    let old = houses.all[0]
    nearby.show(MadeUpComputer())
    let way = way(to: home)
    way.showList()
    way.wake()
    try await until("the house has answered") { way.found == [home.house] }
    way.choose(old)
    XCTAssertEqual(way.house, home.house)
    try await untilOpen(home.house, in: way)
  }

  func testAPersonWhoHasChosenAHouseStaysThere() async throws {
    let (home, office) = (try await place("home"), try await gone("office"))
    for house in [office, home.house] { houses.opened(house) }
    let way = way()
    way.wake()
    way.choose(office)
    try await until("the other house has answered") { way.found == [home.house] }
    try await until("the connection is down") { way.silence == .down }
    try await aWhile()
    XCTAssertEqual(way.house, office)
  }

  func testTheListAlsoHasAHouseThatIsNew() async throws {
    let (home, friend) = (try await place("home"), try await place("friend", name: "Ana’s House"))
    houses.opened(home.house)
    nearby.show(MadeUpComputer())
    let way = way(to: friend)
    way.wake()
    try await untilOpen(home.house, in: way)
    way.showList()
    try await until("the new house is in the list") { way.strangers == [friend.house] }
    XCTAssertEqual(way.silence, .which(nil))
    way.choose(home.house)
    // The next time, it is there only when it has answered again.
    XCTAssertEqual(way.strangers, [])
  }

  func testAPersonTypesAnAddressInTheList() async throws {
    let (home, office) = (try await place("home"), try await place("office"))
    houses.opened(home.house)
    let way = way()
    way.wake()
    try await untilOpen(home.house, in: way)
    way.showList()
    let gone = try await gone("gone")
    way.open(typed: gone.address.url.absoluteString)
    try await until("nothing answers there") { way.silence == .which(.noAnswer) }
    way.choose(home.house)
    try await untilOpen(home.house, in: way)
    way.showList()
    way.open(typed: office.house.address.url.absoluteString)
    try await untilOpen(office.house, in: way)
  }

  func testAnAddressThatAPersonHasTypedCounts() async throws {
    let (home, gone) = (try await place("home"), try await gone("gone"))
    nearby.show(MadeUpComputer())
    let way = way(to: home, beforeField: .zero)
    way.wake()
    way.open(typed: gone.address.url.absoluteString)
    try await until("nothing answers there") { way.silence == .which(.noAnswer) }
    try await until("another house has answered") { way.strangers == [home.house] }
    try await aWhile()
    XCTAssertEqual(way.silence, .which(.noAnswer))
    way.open(typed: home.house.address.url.absoluteString)
    XCTAssertEqual(way.silence, .which(.notFound))
    try await untilOpen(home.house, in: way)
  }

  func testATypedAddressThatDoesNotAnswerIsNoLostConnection() async throws {
    let gone = try await gone("gone")
    let way = way(beforeDown: .seconds(60))
    way.open(typed: gone.address.url.absoluteString)
    XCTAssertEqual(way.silence, .which(.notFound))
    try await until("the app says it") { way.silence == .which(.noAnswer) }
  }

  func testAPersonTypesAnAddressAfterANo() async throws {
    let home = try await place("home")
    nearby.allow(false)
    let way = way(beforeField: .zero)
    way.wake()
    try await until("the app says why") { way.silence == .which(.notAllowed) }
    way.open(typed: "127.0.0.1:\(home.port)")
    try await untilOpen(home.house, in: way)
  }

  func testAHouseThatAPersonForgetsLeavesTheList() async throws {
    let (home, office) = (try await place("home"), try await place("office"))
    for house in [office.house, home.house] { houses.opened(house) }
    let way = way()
    way.wake()
    try await untilOpen(home.house, in: way)
    way.showList()
    let page = way.pages.view
    houses.forget(home.house)
    // Its page can still be there for a moment. It finds Orac again, and says so.
    try await page.evaluateJavaScript("ready(); null")
    try await aWhile()
    XCTAssertEqual(houses.all, [office.house])
    XCTAssertNil(way.house)
    XCTAssertEqual(way.silence, .which(nil))
    way.choose(office.house)
    try await untilOpen(office.house, in: way)
  }

  /// Else it would still talk with the house, behind the list.
  func testThePageOfAHouseThatAPersonForgetsEnds() async throws {
    let home = try await place("home")
    houses.opened(home.house)
    let way = way()
    let window = NSHostingView(rootView: HouseView(way: way))
    window.frame = NSRect(x: 0, y: 0, width: 400, height: 800)
    way.wake()
    try await untilOpen(home.house, in: way)
    way.showList()
    window.layoutSubtreeIfNeeded()
    weak let page = way.pages.view
    houses.forget(home.house)
    try await until("the window has the next view") {
      window.layoutSubtreeIfNeeded()
      return page == nil && way.pages.view.isDescendant(of: window)
    }
  }

  /// A Mac and an iPad can have more windows. The page there would bring the house back.
  func testEachWindowLeavesAHouseThatAPersonForgets() async throws {
    let (home, office) = (try await place("home"), try await place("office"))
    for house in [office.house, home.house] { houses.opened(house) }
    let (one, other, third) = (way(), way(), way())
    for window in [one, other] {
      window.wake()
      try await untilOpen(home.house, in: window)
    }
    third.choose(office.house)
    try await untilOpen(office.house, in: third)
    one.showList()
    let page = other.pages.view
    houses.forget(home.house)
    try await page.evaluateJavaScript("ready(); null")
    try await aWhile()
    XCTAssertEqual(houses.all, [office.house])
    XCTAssertNil(other.house)
    XCTAssertEqual(other.silence, .which(nil))
    XCTAssertEqual(third.house, office.house)
    XCTAssertNil(third.silence)
  }

  /// The pages keep the order of the rooms, the sign-in and the chat.
  func testAHouseThatAPersonForgetsFindsNothingWhenItOpensAgain() async throws {
    let home = try await place("home")
    houses.opened(home.house)
    let way = way()
    way.wake()
    try await untilOpen(home.house, in: way)
    try await way.pages.view.evaluateJavaScript(
      """
      document.cookie = "room=loft; path=/; max-age=60"
      for (const kept of [localStorage, sessionStorage]) kept.setItem("room", "loft")
      null
      """)
    houses.forget(home.house)
    let (store, all) = (stores.of("home"), WKWebsiteDataStore.allWebsiteDataTypes())
    try await until("nothing is left") { await store.dataRecords(ofTypes: all).isEmpty }
    way.choose(home.house)
    try await untilOpen(home.house, in: way)
    let found = try await way.pages.view.evaluateJavaScript(
      "[document.cookie, localStorage.length, sessionStorage.length].join()")
    XCTAssertEqual(found as? String, ",0,0")
  }

  func testAPageHasTheKeyForTheHousesOnlyWhenThereAreTwo() async throws {
    let (home, office) = (try await place("home"), try await place("office"))
    houses.opened(home.house)
    let way = way()
    way.wake()
    try await untilOpen(home.house, in: way)
    let one = try await takes(way.pages)
    XCTAssertFalse(one.contains("houses"))
    way.open(typed: office.house.address.url.absoluteString)
    try await untilOpen(office.house, in: way)
    let two = try await takes(way.pages)
    XCTAssertTrue(two.contains("houses"))
    houses.forget(home.house)
    try await until("the key has gone") { try await !takes(way.pages).contains("houses") }
  }

  /// What the page has heard last about the words that the app takes.
  private func takes(_ pages: Pages) async throws -> [String] {
    var words: [String]?
    try await until("the page has heard what the app takes") {
      words = try await pages.view.evaluateJavaScript("can.at(-1) ?? null") as? [String]
      return words != nil
    }
    return words ?? []
  }

  func testNobodyHearsAPersonWhoIsNotInTheApp() async throws {
    let home = try await place("home")
    houses.opened(home.house)
    for key in [Talk.yes, Talk.hasAllowed] { memory.set(true, forKey: key) }
    let way = way()
    way.wake()
    try await untilOpen(home.house, in: way)
    try await push(way.pages)
    try await way.pages.view.evaluateJavaScript("say('chat'); say('listen', {names: []}); null")
    try await until("the app listens") { ear.isListening }
    way.sleep()
    try await until("the app has stopped") { !ear.isListening }
  }

  // MARK: A key outside the pages that needs a yes

  private func freezer(of house: House) -> Key {
    Key(
      house: house.id, path: "home/kitchen/freezer", name: "Freezer", room: "Kitchen",
      roomPath: "home/kitchen", types: ["switch"])
  }

  /// What the page has heard about such keys.
  private func asks(_ pages: Pages) async throws -> [[String: String]] {
    try await pages.view.evaluateJavaScript("asks") as? [[String: String]] ?? []
  }

  func testThePageAsksForAKeyThatNeedsAYes() async throws {
    let home = try await place("home")
    houses.opened(home.house)
    let way = way()
    way.wake()
    try await untilOpen(home.house, in: way)
    questions.ask(freezer(of: home.house), .off)
    way.askPage()
    try await until("the page has it") { questions.waiting == nil }
    let asks = try await asks(way.pages)
    XCTAssertEqual(asks, [["id": "home/kitchen/freezer", "turn": "off"]])
  }

  func testAKeyWithNoOnAndOffHasNoTurn() async throws {
    let home = try await place("home")
    houses.opened(home.house)
    let way = way()
    questions.ask(freezer(of: home.house), nil)
    way.wake()
    try await until("the page has it") { questions.waiting == nil }
    let asks = try await asks(way.pages)
    XCTAssertEqual(asks, [["id": "home/kitchen/freezer"]])
  }

  /// The person is on the list of the houses, and the last house was another one.
  func testAKeyOpensItsHouse() async throws {
    let (home, office) = (try await place("home"), try await place("office"))
    for house in [home.house, office.house] { houses.opened(house) }
    let way = way()
    way.wake()
    try await untilOpen(office.house, in: way)
    way.showList()
    questions.ask(freezer(of: home.house), .off)
    way.askPage()
    try await untilOpen(home.house, in: way)
    try await until("the page has it") { questions.waiting == nil }
    let asks = try await asks(way.pages)
    XCTAssertEqual(asks.count, 1)
  }

  /// A person can see two windows, and the second one has another house.
  func testOnlyOneWindowAsks() async throws {
    let (home, office) = (try await place("home"), try await place("office"))
    houses.opened(home.house)
    let (first, second) = (way(), way())
    first.wake()
    try await untilOpen(home.house, in: first)
    second.choose(office.house)
    try await untilOpen(office.house, in: second)
    questions.ask(freezer(of: home.house), .off)
    for way in [first, second] { way.askPage() }
    try await until("the page has it") { questions.waiting == nil }
    XCTAssertEqual(second.house, office.house)
    let asks = try await asks(first.pages)
    XCTAssertEqual(asks.count, 1)
  }

  func testTheQuestionWaitsForASilentHouse() async throws {
    let home = try await place("home")
    houses.opened(home.house)
    home.orac.answer("/", .status(500))
    let way = way()
    questions.ask(freezer(of: home.house), .off)
    way.wake()
    try await until("the connection is down") { way.silence == .down }
    XCTAssertNotNil(questions.waiting)
    home.orac.answer("/")
    try await until("the page has it") { questions.waiting == nil }
  }

  func testNobodyMeansAQuestionThatIsTooOld() async throws {
    let home = try await place("home")
    houses.opened(home.house)
    let way = way()
    questions.ask(freezer(of: home.house), .off, for: .zero)
    way.wake()
    XCTAssertNil(questions.waiting)
    try await untilOpen(home.house, in: way)
    let asks = try await asks(way.pages)
    XCTAssertEqual(asks, [])
  }

  func testAHouseThatAPersonHasForgottenAsksNothing() async throws {
    let (home, office) = (try await place("home"), try await place("office"))
    houses.opened(home.house)
    let way = way()
    questions.ask(freezer(of: office.house), .off)
    way.wake()
    XCTAssertNil(questions.waiting)
    XCTAssertEqual(way.house, home.house)
  }

  // MARK: The search itself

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
    way.showList()
    try await until("the app asks") { home.orac.asked.contains("/app/house") }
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

  private func answers(at addresses: Address...) async -> [House] {
    await House.round(at: addresses, beside: [], ports: [], toSettle: .zero).houses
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

  // MARK: The link that makes a phone a trusted one

  func testALinkFindsItsHouseWhileAnotherOneIsOpen() async throws {
    let (home, office) = (try await place("home"), try await place("office", name: "Office"))
    houses.opened(home.house)
    nearby.show(MadeUpComputer())
    let way = way(to: office)
    way.wake()
    try await untilOpen(home.house, in: way)

    way.trust.follow(try link(to: office.house))
    try await until("the app asks") { way.trust.isAsking }
    XCTAssertEqual(way.trust.house, office.house)
    XCTAssertEqual(way.house, home.house)

    way.trust.open(office.house)
    try await untilOpen(office.house, in: way)
  }

  /// Here the open house answers at its number first, because another one is silent.
  func testAPageStaysWhileTheAppLooksForTheHouseOfALink() async throws {
    let (home, office) = (try await place("home"), try await place("office"))
    office.orac.answer("/app/house", .nothing)
    let name = try XCTUnwrap(Address(typed: "localhost:\(home.port)"))
    let here = House(about: home.house.about, address: name)
    for house in [office.house, here] { houses.opened(house) }
    nearby.show(MadeUpComputer())
    let way = way(to: home)
    way.wake()
    try await untilOpen(here, in: way)

    way.trust.follow(try link(to: office.house))
    try await until("the house has answered at its number") { way.found == [home.house] }
    try await aWhile()
    XCTAssertEqual(way.pages.address, name)
    XCTAssertEqual(home.orac.pages, ["/"])
  }

  func testThePageOfAHouseCanHaveSuchALinkToo() async throws {
    let home = try await place("home")
    houses.opened(home.house)
    let way = way(to: home)
    way.wake()
    try await untilOpen(home.house, in: way)
    way.pages.follow(try link(to: home.house))
    try await until("the app asks") { way.trust.isAsking }
  }

  func testALinkWaitsWhileSomethingIsInFrontOfTheApp() async throws {
    let home = try await place("home")
    houses.opened(home.house)
    let way = way(to: home)
    way.wake()
    way.trust.follow(try link(to: home.house))
    way.pause()
    try await until("the house is found") { way.found == [home.house] }
    try await aWhile()
    XCTAssertFalse(way.trust.isAsking)
    way.wake()
    try await until("the app asks") { way.trust.isAsking }
  }

  // MARK: A camera

  /// The person has pushed the tile of a camera on the page of this house.
  private func look(in way: Way) async throws -> Camera {
    try await push(way.pages)
    try await way.pages.view.evaluateJavaScript("say('camera', {id: 'home/porch/camera'}); null")
    try await until("the camera is there") { way.camera != nil }
    return try XCTUnwrap(way.camera)
  }

  /// The camera of a test does nothing before a person shows their face, and here
  /// nobody does.
  private func wayWithACamera(to home: Place) async throws -> Way {
    home.orac.answer("/app/push", .nothing)
    houses.opened(home.house)
    let way = way(to: home)
    way.wake()
    try await untilOpen(home.house, in: way)
    return way
  }

  func testACameraOpensOnlyAfterAPush() async throws {
    let home = try await place("home")
    let way = try await wayWithACamera(to: home)
    try await way.pages.view.evaluateJavaScript("say('camera', {id: 'home/porch/camera'}); null")
    try await aWhile()
    XCTAssertNil(way.camera)
    _ = try await look(in: way)
    try await until("the app asks for the order") { try !home.orac.pushes.isEmpty }
    XCTAssertEqual(
      try home.orac.pushes, [["house": "home", "id": "home/porch/camera", "by": "hand"]])
  }

  func testACameraIsThereOnlyWhileThePersonLooksAtTheApp() async throws {
    let home = try await place("home")
    let way = try await wayWithACamera(to: home)
    let camera = try await look(in: way)
    way.pause()
    XCTAssertTrue(camera.isCovered)
    way.wake()
    XCTAssertFalse(camera.isCovered)
    way.sleep()
    XCTAssertNil(way.camera)
    way.wake()
    XCTAssertNil(way.camera)
  }

  func testVoiceOverReadsTheCameraAndNotThePageBehindIt() async throws {
    setVoiceOver(true)
    defer { setVoiceOver(false) }
    let home = try await place("home")
    let way = try await wayWithACamera(to: home)
    let window = NSHostingView(rootView: HouseView(way: way))
    window.frame = NSRect(x: 0, y: 0, width: 400, height: 800)
    _ = try await look(in: way)
    try await until("VoiceOver reads what is in front") {
      window.layoutSubtreeIfNeeded()
      let read = read(window)
      return read.contains { $0.accessibilityLabel?() == "back to the devices" }
        && !read.contains { $0 === way.pages.view }
    }
  }

  func testThePersonGoesBackFromACamera() async throws {
    let home = try await place("home")
    let way = try await wayWithACamera(to: home)
    try await look(in: way).leave()
    XCTAssertNil(way.camera)
  }

  func testASecondPushOpensNoSecondCamera() async throws {
    let home = try await place("home")
    let way = try await wayWithACamera(to: home)
    let camera = try await look(in: way)
    try await push(way.pages)
    try await way.pages.view.evaluateJavaScript("say('camera', {id: 'home/porch/camera'}); null")
    try await aWhile()
    XCTAssertTrue(way.camera === camera)
  }

  /// Else the person would not see what the app wants to know.
  func testACameraMakesRoomForTheHousesAndForAQuestion() async throws {
    let home = try await place("home")
    let way = try await wayWithACamera(to: home)
    _ = try await look(in: way)
    way.showList()
    XCTAssertNil(way.camera)
    way.choose(home.house)
    _ = try await look(in: way)
    questions.ask(freezer(of: home.house), .off)
    way.askPage()
    XCTAssertNil(way.camera)
    _ = try await look(in: way)
    houses.forget(home.house)
    XCTAssertNil(way.camera)
  }
}
