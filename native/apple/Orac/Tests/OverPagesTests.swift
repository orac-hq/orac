import SwiftUI
import XCTest

@testable import Orac

/// What comes over the pages of a house: a question, a link, a camera.
@MainActor
final class OverPagesTests: MadeUpWayTests {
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

  // MARK: The link that makes a phone a trusted one

  private func link(to house: House) throws -> TrustLink {
    let link = "com.geodica.orac.test://trust?house=\(house.id)&code=secret"
    return try XCTUnwrap(TrustLink(try XCTUnwrap(URL(string: link))))
  }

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
    let way = way(to: home, forPage: .seconds(60))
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

  /// The app opens another house by itself only for a person who has just come. The
  /// question for their face covers the app for a moment, and they are still here.
  func testACameraKeepsThePersonInItsHouse() async throws {
    let (home, office) = (try await place("home"), try await place("office"))
    houses.opened(office.house)
    let way = try await wayWithACamera(to: home)
    _ = try await look(in: way)
    home.orac.stop()
    try await way.pages.view.evaluateJavaScript("say('lost'); null")
    try await until("the other house has answered") { way.found == [office.house] }
    try await aWhile()
    XCTAssertEqual(way.house, home.house)
    way.pause()
    way.wake()
    try await aWhile()
    XCTAssertEqual(way.house, home.house)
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
