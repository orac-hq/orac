import Network
import WebKit
import XCTest

@testable import Orac

/// The pages of a made-up Orac on this Mac, in the app's own view.
@MainActor
final class PagesTests: XCTestCase {
  private var opened: [URL] = []
  private let stores = MadeUpStores()
  private var memory = UserDefaults()
  /// Nobody talks in these tests. So no page asks for the microphone of this Mac.
  private lazy var talk = Talk(ear: MadeUpEar(), memory: memory)

  override func setUp() async throws { memory = try aMemory() }

  /// Pages with little patience, so that no test waits long.
  private func pages(
    beforeWords: Duration = .milliseconds(200), forAnswer: Duration = .seconds(1)
  ) -> Pages {
    let patience = Pages.Patience(
      beforeWords: beforeWords, beforeReconnecting: .milliseconds(50),
      beforeDown: .milliseconds(250), forAnswer: forAnswer, afterNo: .milliseconds(50))
    return Pages(patience: patience, talk: talk, store: stores.of) { [weak self] in
      self?.opened.append($0)
    }
  }

  private func start(_ orac: MadeUpOrac) async throws -> String {
    addTeardownBlock { orac.stop() }
    return try await orac.start()
  }

  /// The pages of this house, once its first page is there. On a slow computer
  /// that takes a while, and the app asks for it only once.
  private func open(_ orac: MadeUpOrac) async throws -> Pages {
    let pages = pages(forAnswer: .seconds(10))
    pages.open(Address(typed: try await start(orac)))
    try await until("the page is there") { pages.stage == .open }
    return pages
  }

  /// The system refuses http to such a name, if the app does not ask for it.
  func testTheFullNameOfAComputerAtHomeNeedsNoHttps() async throws {
    let orac = try MadeUpOrac()
    let address = Address(typed: try await start(orac))
    let port = try XCTUnwrap(address?.origin?.port)
    let end = NWEndpoint.hostPort(host: "127.0.0.1", port: .init(integerLiteral: UInt16(port)))
    let proxy = ProxyConfiguration(httpCONNECTProxy: end)
    let line = URLSessionConfiguration.ephemeral
    line.proxyConfigurations = [proxy]
    stores.of("made-up").proxyConfigurations = [proxy]
    let pages = Pages(talk: talk, line: URLSession(configuration: line), store: stores.of) { _ in }
    pages.open(Address(typed: "orac.house.example"))
    try await until("the page is there") { pages.stage == .open }
    XCTAssertEqual(pages.view.url?.absoluteString, "http://orac.house.example:4650/")
  }

  func testASilentHouseOpensAsSoonAsItAnswers() async throws {
    let orac = try MadeUpOrac(.nothing)
    let pages = pages()
    pages.open(Address(typed: try await start(orac)))
    XCTAssertEqual(pages.stage, .opening)
    try await until("the app is reconnecting") { pages.stage == .reconnecting }
    try await until("the connection is down") { pages.stage == .down }
    orac.answer(MadeUpOrac.page)
    try await until("the page is there") { pages.stage == .open }
  }

  func testAPersonWhoComesBackReadsFirstThatTheAppIsReconnecting() async throws {
    let orac = try MadeUpOrac(.status(502))
    let pages = pages()
    pages.open(Address(typed: try await start(orac)))
    try await until("the connection is down") { pages.stage == .down }
    pages.wake()
    XCTAssertEqual(pages.stage, .away)
    try await until("the app is reconnecting") { pages.stage == .reconnecting }
    try await until("the connection is down again") { pages.stage == .down }
  }

  /// The last question can still wait for a while, eg when the person was away
  /// from home.
  func testTheAppAsksAtOnceWhenAPersonComesBack() async throws {
    let orac = try MadeUpOrac(.nothing)
    let pages = pages(forAnswer: .seconds(60))
    pages.open(Address(typed: try await start(orac)))
    try await until("the app is reconnecting") { pages.stage == .reconnecting }
    orac.answer(MadeUpOrac.page)
    pages.wake()
    try await until("the page is there") { pages.stage == .open }
  }

  func testAPageThatComesBackSoonStays() async throws {
    let orac = try MadeUpOrac(.status(502))
    let pages = pages()
    pages.open(Address(typed: try await start(orac)))
    try await until("the app is reconnecting") { pages.stage == .reconnecting }
    orac.answer(MadeUpOrac.page)
    try await until("the page is there") { pages.stage == .open }
    // The second line would come by now.
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertEqual(pages.stage, .open)
  }

  func testAPageThatIsThereStaysWhenAPersonComesBack() async throws {
    let orac = try MadeUpOrac()
    let pages = try await open(orac)
    pages.wake()
    XCTAssertEqual(pages.stage, .open)
    XCTAssertEqual(orac.pages, ["/"])
  }

  func testAHouseThatSaysNoIsSilentUntilItSaysYes() async throws {
    let orac = try MadeUpOrac(.status(502))
    let pages = pages()
    pages.open(Address(typed: try await start(orac)))
    try await until("the app has asked again") { orac.pages.count > 2 }
    XCTAssertTrue(pages.stage.isSilent)
    orac.answer(MadeUpOrac.page)
    try await until("the page is there") { pages.stage == .open }
  }

  /// Such a page goes on asking by itself. A new one would lose the words that a
  /// person has typed there.
  func testAPageThatHasLostOracStaysAndComesBackByItself() async throws {
    let orac = try MadeUpOrac()
    let pages = try await open(orac)
    try await pages.view.evaluateJavaScript("say('lost'); null")
    try await until("the app is reconnecting") { pages.stage == .reconnecting }
    try await until("the connection is down") { pages.stage == .down }
    try await pages.view.evaluateJavaScript("say('lost'); null")
    XCTAssertEqual(pages.stage, .down, "A page says it once more, and that is no new loss.")
    pages.wake()
    XCTAssertTrue(pages.stage.isSilent)
    try await pages.view.evaluateJavaScript("say('ready'); null")
    try await until("the page is there") { pages.stage == .open }
    XCTAssertEqual(orac.pages, ["/"])
  }

  func testAShortGapIsOverBeforeTheAppSaysAWord() async throws {
    let pages = try await open(MadeUpOrac())
    var stages: [Pages.Stage] = []
    pages.changed = { [unowned pages] in stages.append(pages.stage) }
    try await pages.view.evaluateJavaScript("say('lost'); say('ready'); null")
    try await until("the page is back") { stages.last == .open }
    XCTAssertEqual(stages, [.away, .open])
  }

  func testAPageSaysWhichHouseItIsOf() async throws {
    let pages = try await open(MadeUpOrac(house: "home", name: "Ana’s House"))
    XCTAssertEqual(pages.house?.id, "home")
    XCTAssertEqual(pages.house?.name, "Ana’s House")
    XCTAssertEqual(pages.house?.address, pages.address)
    try await pages.view.evaluateJavaScript(
      "say('ready', {house: {id: 'home', name: 'Home'}}); null")
    try await until("the app has the new name") { pages.house?.name == "Home" }
  }

  /// In another network, another Orac can have the address.
  func testNoPageOpensBeforeItsHouseAnswers() async throws {
    let orac = try MadeUpOrac(MadeUpOrac.page, ["/app/house": .house("beach")])
    let pages = pages()
    pages.open(Address(typed: try await start(orac)), of: "home")
    try await until("the connection is down") { pages.stage == .down }
    try await until("the app has asked again") { orac.asked.count > 2 }
    XCTAssertEqual(orac.pages, [])
    orac.answer("/app/house", .house("home"))
    try await until("the page is there") { pages.stage == .open }
  }

  /// A page of Orac loads itself again after an update, or when it cannot go on.
  func testAPageThatLoadsItselfWaitsForItsHouseToo() async throws {
    let orac = try MadeUpOrac()
    let pages = try await open(orac)
    orac.answer("/app/house", .house("beach"))
    try await pages.view.evaluateJavaScript("location.reload(); null")
    try await until("the connection is down") { pages.stage == .down }
    XCTAssertEqual(orac.pages, ["/"])
    orac.answer("/app/house", .house("made-up"))
    try await until("the page is there") { pages.stage == .open }
    XCTAssertEqual(orac.pages, ["/", "/"])
  }

  func testAStepBackOnAPageAsksNobody() async throws {
    let orac = try MadeUpOrac()
    let pages = try await open(orac)
    try await pages.view.evaluateJavaScript("history.pushState({}, '', '/chat'); null")
    let asked = orac.asked
    pages.view.goBack()
    try await until("the page before is there") { pages.view.url?.path() == "/" }
    XCTAssertEqual(orac.asked, asked)
    XCTAssertEqual(pages.stage, .open)
  }

  /// The app asks again for a page that does not say that it is there. When the
  /// page then says it, the next one is already on its way.
  func testAPageThatGoesInAMomentDoesNotCount() async throws {
    let orac = try MadeUpOrac(.page(MadeUpOrac.page(saysReadyAfter: 700)))
    let pages = pages(forAnswer: .milliseconds(500))
    pages.open(Address(typed: try await start(orac)))
    try await until("the app has asked") { orac.pages.count == 1 }
    orac.answer(.nothing)
    try await until("the app has asked again") { orac.pages.count == 2 }
    try await Task.sleep(for: .milliseconds(400))
    XCTAssertTrue(pages.stage.isSilent)
    orac.answer(MadeUpOrac.page)
    try await until("the page is there") { pages.stage == .open }
  }

  func testAPageThatHasBegunToComeGetsMoreTime() async throws {
    let orac = try MadeUpOrac(.slowPage(.milliseconds(600)))
    let address = try await start(orac)
    // The first page of all takes a while, because the system starts a process.
    let pages = pages()
    pages.open(Address(typed: try await start(MadeUpOrac())))
    try await until("the first page is there") { pages.stage == .open }
    pages.open(Address(typed: address))
    try await until("the slow page is there") { pages.stage == .open }
    XCTAssertEqual(orac.pages, ["/"])
  }

  /// The house has answered then, so nobody reads that the app is reconnecting.
  func testAPageThatHasBegunToComeNeedsNoWords() async throws {
    let address = try await start(MadeUpOrac(.slowPage(.milliseconds(1_200))))
    // The first page of all takes a while, because the system starts a process.
    let pages = pages(beforeWords: .seconds(2), forAnswer: .seconds(10))
    pages.open(Address(typed: try await start(MadeUpOrac())))
    try await until("the first page is there") { pages.stage == .open }
    var stages: [Pages.Stage] = []
    pages.changed = { [unowned pages] in stages.append(pages.stage) }
    pages.open(Address(typed: address))
    try await until("the slow page is there") { pages.stage == .open }
    XCTAssertEqual(stages, [.opening, .open])
  }

  func testAPageOfSomethingElseDoesNotOpen() async throws {
    let other = MadeUpOrac.Answer.page("<p>The page of something else</p>")
    let orac = try MadeUpOrac(other, ["/app/house": other])
    let pages = pages()
    pages.open(Address(typed: try await start(orac)))
    try await until("the connection is down") { pages.stage == .down }
    XCTAssertEqual(orac.pages, [])
  }

  func testAPageThatDoesNotSayThatItIsThereDoesNotCount() async throws {
    let silent = MadeUpOrac.Answer.page("<p>A page</p>", after: .milliseconds(300))
    let orac = try MadeUpOrac(silent)
    let pages = pages()
    pages.open(Address(typed: try await start(orac)))
    try await until("the connection is down") { pages.stage == .down }
    try await until("the app has asked again") { orac.pages.count > 1 }
    XCTAssertEqual(pages.stage, .down)
  }

  func testAnAddressThatIsNoneIsSilent() {
    let pages = pages()
    pages.open(Address(typed: "my house"))
    XCTAssertTrue(pages.stage.isSilent)
  }

  func testAPersonWhoLeavesAHouseHearsNoMoreOfIt() async throws {
    let orac = try MadeUpOrac(.nothing)
    let pages = pages()
    pages.open(Address(typed: try await start(orac)))
    try await until("the app has asked") { orac.pages.count == 1 }
    pages.close()
    orac.answer(MadeUpOrac.page)
    try await Task.sleep(for: .milliseconds(1_200))
    XCTAssertEqual(pages.stage, .nowhere)
    XCTAssertEqual(orac.pages, ["/"])
  }

  func testThePageOfTheOldHouseSaysNothingAboutTheNewOne() async throws {
    let orac = try MadeUpOrac()
    let pages = try await open(orac)
    let old = pages.view
    orac.answer("/app/house", .house("new"))
    pages.open(pages.address, of: "new")
    try await until("the page of the new one is there") { pages.stage == .open }
    try await old.evaluateJavaScript("say('lost'); null")
    try await Task.sleep(for: .milliseconds(100))
    XCTAssertEqual(pages.stage, .open)
  }

  func testAPageThatEndsWhileItOpensDoesNotComeBackAtOnce() async throws {
    let orac = try MadeUpOrac(.nothing)
    let pages = pages(beforeWords: .seconds(60))
    pages.open(Address(typed: try await start(orac)))
    try await until("the app has asked") { orac.pages.count == 1 }
    end(pages)
    try await until("the app is reconnecting") { pages.stage == .reconnecting }
  }

  func testTheSamePageComesBackWhenTheSystemEndedIt() async throws {
    let orac = try MadeUpOrac()
    let pages = try await open(orac)
    try await pages.view.evaluateJavaScript("history.pushState({}, '', '/rooms'); null")
    end(pages)
    try await until("the app has asked again") { orac.pages.count == 2 }
    try await until("the page is there") { pages.stage == .open }
    XCTAssertEqual(orac.pages, ["/", "/rooms"])
  }

  func testTheFirstPageComesInThePlaceOfOneThatIsGone() async throws {
    let orac = try MadeUpOrac(MadeUpOrac.page, ["/devices/lamp": .status(404)])
    let pages = try await open(orac)
    try await pages.view.evaluateJavaScript("history.pushState({}, '', '/devices/lamp'); null")
    end(pages)
    try await until("the app has asked twice more") { orac.pages.count == 3 }
    try await until("the page is there") { pages.stage == .open }
    XCTAssertEqual(orac.pages, ["/", "/devices/lamp", "/"])
  }

  /// Ends the process of the page, as the system does.
  private func end(_ pages: Pages) {
    pages.view.perform(NSSelectorFromString("_killWebContentProcessAndResetState"))
  }

  func testAWordThatTheAppDoesNotKnowDoesNothing() async throws {
    let orac = try MadeUpOrac(
      .page(
        """
        <script>
          for (const said of ["ready", {word: "nonsense"}, {word: 7}, {ready: true}, null])
            webkit.messageHandlers.orac.postMessage(said)
        </script>
        """))
    let pages = pages()
    pages.open(Address(typed: try await start(orac)))
    try await until("the app is reconnecting") { pages.stage == .reconnecting }
  }

  func testAWordOfTheAppReachesThePage() async throws {
    let pages = try await open(MadeUpOrac())
    try await pages.view.evaluateJavaScript(
      "window.heard = 0; addEventListener('orac:fingers', () => heard++); null")
    pages.tell(.fingers)
    try await until("the page has heard it") {
      try await pages.view.evaluateJavaScript("heard") as? Int == 1
    }
  }

  func testALinkToAnotherPlaceOpensInTheBrowser() async throws {
    let pages = try await open(MadeUpOrac())
    let page = pages.view.url
    try await click("https://elsewhere.example/a", in: pages)
    try await until("the browser gets it") { !opened.isEmpty }
    XCTAssertEqual(opened.map(\.absoluteString), ["https://elsewhere.example/a"])
    XCTAssertEqual(pages.view.url, page)
  }

  func testALinkForAnotherWindowOpensInTheBrowser() async throws {
    let orac = try MadeUpOrac()
    let pages = try await open(orac)
    try await click("/chat", in: pages, target: "_blank")
    try await until("the browser gets it") { !opened.isEmpty }
    XCTAssertEqual(opened.map(\.path), ["/chat"])
    XCTAssertEqual(orac.pages, ["/"])
  }

  func testAFormThatLeadsToAnotherPlaceOpensThatInTheBrowser() async throws {
    let orac = try MadeUpOrac(
      MadeUpOrac.page, ["/sign-in": .moved(to: "https://elsewhere.example/login")])
    let pages = try await open(orac)
    try await pages.view.evaluateJavaScript(
      """
      const form = Object.assign(document.createElement("form"), {method: "post", action: "/sign-in"})
      document.body.append(form)
      form.submit()
      """)
    try await until("the browser gets it") { !opened.isEmpty }
    XCTAssertEqual(opened.map(\.absoluteString), ["https://elsewhere.example/login"])
    XCTAssertEqual(pages.stage, .open)
  }

  func testALinkThatIsNoWebPageOpensNothing() async throws {
    let pages = try await open(MadeUpOrac())
    for link in ["file:///etc/hosts", "shortcuts://run"] { try await click(link, in: pages) }
    // This one comes after them, so the app has seen all three.
    try await click("https://elsewhere.example/", in: pages)
    try await until("the browser gets the last one") { !opened.isEmpty }
    XCTAssertEqual(opened.map(\.absoluteString), ["https://elsewhere.example/"])
  }

  func testALinkForATrustedPhoneStaysInTheApp() async throws {
    let pages = try await open(MadeUpOrac())
    var links: [TrustLink] = []
    pages.follow = { links.append($0) }
    let link = "com.geodica.orac://trust?house=home&code=secret"
    try await click(link, in: pages, target: "_blank")
    try await until("the app has it") { !links.isEmpty }
    XCTAssertEqual(links, [try XCTUnwrap(URL(string: link).flatMap(TrustLink.init))])
    XCTAssertEqual(opened, [])
    XCTAssertEqual(pages.stage, .open)
  }

  private func click(_ link: String, in pages: Pages, target: String = "") async throws {
    _ = try await pages.view.callAsyncJavaScript(
      """
      const a = Object.assign(document.createElement("a"), {href: link, target})
      document.body.append(a)
      a.click()
      """,
      arguments: ["link": link, "target": target], contentWorld: .page)
  }

  func testNothingFromAnotherPlaceComesIntoTheApp() async throws {
    let other = try MadeUpOrac()
    let place = try await start(other)
    let orac = try MadeUpOrac(
      .page(
        """
        <iframe src="http://\(place)/frame"></iframe>
        <script>
          location.href = "http://\(place)/page"
          setTimeout(() => webkit.messageHandlers.orac.postMessage({word: "ready"}), 200)
        </script>
        """))
    _ = try await open(orac)
    XCTAssertEqual(other.asked, [])
    XCTAssertEqual(opened, [])
  }

  /// Also not at the same address.
  func testAHouseGetsNothingThatThePagesOfAnotherOneKeep() async throws {
    let orac = try MadeUpOrac()
    let pages = try await open(orac)
    let (address, kept) = (pages.address, "document.cookie + ' ' + localStorage.length")
    try await pages.view.evaluateJavaScript(
      "document.cookie = 'room=loft; path=/'; localStorage.setItem('room', 'loft'); null")
    orac.answer("/app/house", .house("beach"))
    pages.open(address, of: "beach")
    try await until("the other house is there") { pages.stage == .open }
    let beach = try await pages.view.evaluateJavaScript(kept) as? String
    XCTAssertEqual(beach, " 0")
    orac.answer("/app/house", .house("made-up"))
    pages.open(address, of: "made-up")
    try await until("the first house is there") { pages.stage == .open }
    let home = try await pages.view.evaluateJavaScript(kept) as? String
    XCTAssertEqual(home, "room=loft 1")
  }

  func testEachHouseHasItsOwnPlaceForWhatItsPagesKeep() {
    let ids = ["home", "beach", "home"].map { WKWebsiteDataStore.of($0).identifier }
    XCTAssertNotNil(ids[0])
    XCTAssertNotEqual(ids[0], ids[1])
    XCTAssertEqual(ids[0], ids[2])
  }

  /// WebKit has a list of what each site has kept, but no computer with a name of
  /// its own at home is on it, eg `orac`.
  func testNothingStaysOfAHouseThatIsForgotten() async throws {
    let (pages, cookies) = (pages(), stores.of("home").httpCookieStore)
    for host in ["orac", "orac.local", "192.168.77.5"] {
      let cookie = HTTPCookie(properties: [
        .domain: host, .path: "/", .name: "room", .value: "loft",
      ])
      await cookies.setCookie(try XCTUnwrap(cookie))
    }
    pages.forget("beach")
    pages.forget("home")
    try await until("nothing is left") { await cookies.allCookies().isEmpty }
  }

  func testAWindowThatClosesTakesItsPageWithIt() async throws {
    var pages: Pages? = try await open(MadeUpOrac())
    weak let view = pages?.view
    pages = nil
    try await until("the page has gone") { view == nil }
  }
}
