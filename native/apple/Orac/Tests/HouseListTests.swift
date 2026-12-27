import SwiftUI
import WebKit
import XCTest

@testable import Orac

/// The list of the houses.
@MainActor
final class HouseListTests: MadeUpWayTests {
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
  private func keepSomething(in pages: Pages) async throws {
    try await pages.view.evaluateJavaScript(
      """
      document.cookie = "room=loft; path=/; max-age=60"
      for (const kept of [localStorage, sessionStorage]) kept.setItem("room", "loft")
      null
      """)
  }

  func testAHouseThatAPersonForgetsFindsNothingWhenItOpensAgain() async throws {
    let home = try await place("home")
    houses.opened(home.house)
    let way = way()
    way.wake()
    try await untilOpen(home.house, in: way)
    try await keepSomething(in: way.pages)
    houses.forget(home.house)
    let (store, all) = (stores.of("home"), WKWebsiteDataStore.allWebsiteDataTypes())
    try await until("nothing is left") { await store.dataRecords(ofTypes: all).isEmpty }
    way.choose(home.house)
    try await untilOpen(home.house, in: way)
    let found = try await way.pages.view.evaluateJavaScript(
      "[document.cookie, localStorage.length, sessionStorage.length].join()")
    XCTAssertEqual(found as? String, ",0,0")
  }

  /// Somebody has installed Orac anew. In one window, the person says that it is theirs.
  func testANewOracTakesThePlaceOfTheOldOneInEachWindow() async throws {
    let home = try await place("home")
    houses.opened(home.house)
    let (one, other) = (way(), way())
    for window in [one, other] {
      window.wake()
      try await untilOpen(home.house, in: window)
    }
    try await keepSomething(in: one.pages)
    let (store, all) = (stores.of("home"), WKWebsiteDataStore.allWebsiteDataTypes())
    try await until("the page has kept it") { await !store.dataRecords(ofTypes: all).isEmpty }
    home.orac.answer(MadeUpOrac.page(of: "new"))
    home.orac.answer("/app/house", .house("new"))
    let new = House(about: .init(id: "new", name: "Home"), address: home.house.address)
    one.choose(new)
    for window in [one, other] { try await untilOpen(new, in: window) }
    XCTAssertEqual(houses.all, [new])
    try await until("nothing of the old one is left") {
      await store.dataRecords(ofTypes: all).isEmpty
    }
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

  func testEachWindowGetsTheKeyForTheHousesWithTheSecondOne() async throws {
    let (home, office) = (try await place("home"), try await place("office"))
    houses.opened(home.house)
    let (one, other) = (way(), way())
    one.wake()
    try await untilOpen(home.house, in: one)
    other.open(typed: office.house.address.url.absoluteString)
    try await untilOpen(office.house, in: other)
    try await until("the key is there") { try await takes(one.pages).contains("houses") }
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
}
