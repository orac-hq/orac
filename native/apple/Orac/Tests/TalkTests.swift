import XCTest

@testable import Orac

/// A person talks to Orac on a made-up page.
@MainActor
final class TalkTests: XCTestCase {
  private let ear = MadeUpEar()
  private let stores = MadeUpStores()
  private var memory = UserDefaults()

  override func setUp() async throws {
    let name = UUID().uuidString
    memory = try XCTUnwrap(UserDefaults(suiteName: name))
    addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
  }

  /// A page that keeps each word of the app, and what came with it.
  private static let page = MadeUpOrac.Answer.page(
    """
    <script>
      const heard = []
      const say = (word, more) => webkit.messageHandlers.orac.postMessage({word, ...more})
      for (const word of ["can", "heard"])
        addEventListener(`orac:${word}`, ({detail}) => heard.push(detail))
      addEventListener("orac:leave", () => location.pathname === "/chat" && history.back())
      say("ready")
    </script>
    """)

  private func open(
    _ ear: MadeUpEar? = nil, isAllowed: Bool = true, patience: Talk.Patience = .init(),
    afterPush: Duration = .seconds(5)
  ) async throws -> Pages {
    let orac = try MadeUpOrac(Self.page)
    addTeardownBlock { orac.stop() }
    if isAllowed { for key in [Talk.yes, Talk.hasAllowed] { memory.set(true, forKey: key) } }
    let pages = Pages(
      patience: .init(afterPush: afterPush),
      talk: Talk(ear: ear ?? self.ear, patience: patience, memory: memory), store: stores.of)
    pages.open(Address(typed: try await orac.start()))
    try await until("the page is there") { pages.stage == .open }
    try await until("the page has heard what the app can do") {
      try await heard(by: pages).count == 1
    }
    return pages
  }

  /// The person opens the chat with the microphone.
  private func openChat(in pages: Pages) async throws {
    try await push(pages)
    try await run("history.pushState({}, '', '/chat'); say('chat')", in: pages)
    try await run("say('listen', {names: ['Living Room', 'Lamp']})", in: pages)
  }

  private func run(_ script: String, in pages: Pages) async throws {
    try await pages.view.evaluateJavaScript(script + "; null")
  }

  private func heard(by pages: Pages) async throws -> [[String: Any]] {
    try await pages.view.evaluateJavaScript("heard") as? [[String: Any]] ?? []
  }

  /// What the page knows now of the words, and whether the phone listens.
  private func isLast(_ words: String, _ listens: Bool, in pages: Pages) async throws -> Bool {
    let last = try await heard(by: pages).last
    return last?["words"] as? String == words && last?["listens"] as? Bool == listens
  }

  func testNothingHappensBeforeTheYes() async throws {
    let pages = try await open(isAllowed: false)
    try await openChat(in: pages)
    try await until("the app asks") { pages.talk.isAsking }
    try await run("say('tick')", in: pages)
    XCTAssertEqual(ear.asked, [])
    pages.talk.answer(true)
    try await until("the phone listens") { ear.isListening }
    XCTAssertFalse(pages.talk.isAsking)
    XCTAssertEqual(ear.asked, [["Living Room", "Lamp"]])
  }

  func testThePhoneListensOnlyAfterAPush() async throws {
    let pages = try await open()
    try await run("say('chat'); say('listen', {names: []})", in: pages)
    try await until("the page knows that nobody listens") {
      try await isLast("", false, in: pages)
    }
    // A page can make up a push, but the app sees that no person has done it.
    try await run("document.body.click(); say('listen', {names: ['Lamp']})", in: pages)
    try await until("the page knows it again") { try await heard(by: pages).count == 3 }
    XCTAssertEqual(ear.asked, [])
  }

  func testThePushIsNotLongAgo() async throws {
    let pages = try await open(afterPush: .milliseconds(100))
    try await push(pages)
    try await Task.sleep(for: .milliseconds(200))
    try await run("say('chat'); say('listen', {names: []})", in: pages)
    try await until("the page knows that nobody listens") {
      try await isLast("", false, in: pages)
    }
    XCTAssertEqual(ear.asked, [])
  }

  func testAfterAYesTheAppNeverAsksAgain() async throws {
    let first = try await open(isAllowed: false)
    first.talk.open()
    first.talk.answer(true)
    let second = try await open(isAllowed: false)
    try await openChat(in: second)
    try await until("the phone listens") { ear.isListening }
    XCTAssertFalse(second.talk.isAsking)
  }

  func testANoClosesTheChatAndTheNextPushAsksAgain() async throws {
    let pages = try await open(isAllowed: false)
    try await openChat(in: pages)
    try await until("the app asks") { pages.talk.isAsking }
    pages.talk.answer(false)
    try await until("the chat has gone") { pages.view.url?.path() == "/" }
    XCTAssertFalse(pages.talk.isAsking)
    XCTAssertEqual(ear.asked, [])
    try await openChat(in: pages)
    try await until("the app asks again") { pages.talk.isAsking }
  }

  func testTheDeviceLearnsTheNameOnlyAfterAYes() async throws {
    let pages = try await open(isAllowed: false)
    pages.talk.answer(true)
    // A page says it again when it has lost Orac for a moment.
    try await run("say('ready')", in: pages)
    try await until("the device learns") { !ear.lessons.isEmpty }
    XCTAssertEqual(ear.lessons, [0])
  }

  /// So the second sentence of a person already has it. While they talk, a page can
  /// say again that it is there.
  func testTheDeviceLearnsTheNameRightAfterTheFirstTalk() async throws {
    let pages = try await open(isAllowed: false)
    try await openChat(in: pages)
    try await until("the app asks") { pages.talk.isAsking }
    pages.talk.answer(true)
    try await until("the phone listens") { ear.isListening }
    try await run("say('ready')", in: pages)
    ear.say("Turn")
    try await until("the page has the word") { try await isLast("Turn", true, in: pages) }
    ear.end()
    try await until("the device learns") { !ear.lessons.isEmpty }
    XCTAssertEqual(ear.lessons, [1])
  }

  func testAPersonWhoBeginsAgainAtOnceTalksWithNoLessonBesideIt() async throws {
    let ear = MadeUpEar(endsAfter: .milliseconds(200))
    let pages = try await open(ear)
    try await until("the device learns") { ear.lessons == [0] }
    try await openChat(in: pages)
    try await until("the phone listens") { ear.isListening }
    try await run("say('stop'); say('listen', {names: ['Lamp']})", in: pages)
    try await until("the device learns again") { ear.lessons.count == 2 }
    XCTAssertEqual(ear.lessons, [0, 2])
  }

  /// The switch has only a name, and the question says all that goes out.
  func testTheAppAsksFirstAlsoWhenTheSwitchIsOn() async throws {
    memory.set(true, forKey: Talk.yes)
    let pages = try await open(isAllowed: false)
    try await openChat(in: pages)
    try await until("the app asks") { pages.talk.isAsking }
    XCTAssertEqual(ear.asked, [])
  }

  func testTheChatClosesWhenAPersonTakesTheirYesBack() async throws {
    memory.set(true, forKey: Talk.yes)
    let pages = try await open(isAllowed: false)
    try await openChat(in: pages)
    try await until("the app asks") { pages.talk.isAsking }
    pages.talk.answer(true)
    try await until("the phone listens") { ear.isListening }
    memory.set(false, forKey: Talk.yes)
    try await until("the chat has gone") { pages.view.url?.path() == "/" }
    try await until("the phone has stopped") { !ear.isListening }
    try await openChat(in: pages)
    try await until("the app asks again") { pages.talk.isAsking }
  }

  /// The page can have lost Orac while the person was in the settings.
  func testTheChatClosesAlsoWhenThePageComesBackLater() async throws {
    let pages = try await open()
    try await openChat(in: pages)
    try await run("say('lost')", in: pages)
    try await until("the page has lost Orac") { pages.stage == .reconnecting }
    memory.set(false, forKey: Talk.yes)
    try await until("the phone has stopped") { !ear.isListening }
    XCTAssertEqual(pages.view.url?.path(), "/chat")
    try await run("say('ready')", in: pages)
    try await until("the chat has gone") { pages.view.url?.path() == "/" }
  }

  func testTheAppDoesNotAskWhenTheSwitchIsOnAgain() async throws {
    let pages = try await open()
    for isOn in [false, true] { memory.set(isOn, forKey: Talk.yes) }
    try await openChat(in: pages)
    try await until("the phone listens") { ear.isListening }
    XCTAssertFalse(pages.talk.isAsking)
  }

  func testTheWordsGoToThePageAsAPersonSaysThem() async throws {
    let pages = try await open()
    try await openChat(in: pages)
    try await until("the page knows that it listens") { try await isLast("", true, in: pages) }
    for words in ["Turn", "Turn both off"] {
      ear.say(words)
      try await until("the page has them") { try await isLast(words, true, in: pages) }
    }
    ear.end()
    try await until("the page knows the end") { try await isLast("", false, in: pages) }
  }

  func testThePhoneStopsWhenThePageSaysSo() async throws {
    let pages = try await open()
    try await openChat(in: pages)
    ear.say("Turn")
    try await until("the page has it") { try await isLast("Turn", true, in: pages) }
    try await run("say('stop')", in: pages)
    try await until("the phone has stopped") { !ear.isListening }
    // The page has ended it, so it hears no more.
    let known = try await isLast("Turn", true, in: pages)
    XCTAssertTrue(known)
  }

  func testTheNextTimeWaitsUntilTheMicrophoneIsFree() async throws {
    let ear = MadeUpEar(endsAfter: .milliseconds(200))
    let pages = try await open(ear)
    try await openChat(in: pages)
    try await until("the phone listens") { ear.isListening }
    try await run("say('stop'); say('listen', {names: ['Lamp']})", in: pages)
    try await until("it listens again") { ear.asked.last == ["Lamp"] }
    XCTAssertEqual(ear.mostAtOnce, 1)
  }

  func testThePhoneNeverListensAfterTheLastStop() async throws {
    let ear = MadeUpEar(endsAfter: .milliseconds(200))
    let pages = try await open(ear)
    try await openChat(in: pages)
    try await until("the phone listens") { ear.isListening }
    try await run("say('stop'); say('listen', {names: ['Lamp']}); say('stop')", in: pages)
    try await until("the phone has stopped") { !ear.isListening }
    try await Task.sleep(for: .milliseconds(100))
    XCTAssertEqual(ear.asked.count, 1)
  }

  func testThePhoneStopsWhenAPersonLeavesTheApp() async throws {
    let pages = try await open()
    try await openChat(in: pages)
    try await until("the phone listens") { ear.isListening }
    pages.talk.end()
    try await until("the phone has stopped") { !ear.isListening }
    try await until("the page knows it") { try await isLast("", false, in: pages) }
  }

  /// On a Mac, the window of the app can still be in sight then.
  func testTheAppStopsWhenAnotherOneComesToTheFront() async throws {
    let pages = try await open()
    try await openChat(in: pages)
    try await until("the page knows that it listens") { try await isLast("", true, in: pages) }
    pages.talk.leaveApp()
    try await until("the app has stopped") { !ear.isListening }
    try await until("the page knows it") { try await isLast("", false, in: pages) }
  }

  func testTheQuestionAboutTheMicrophoneIsNoOtherApp() async throws {
    let ear = MadeUpEar(startsAfter: .milliseconds(200))
    let pages = try await open(ear)
    try await openChat(in: pages)
    try await until("the question is there") { ear.asked.count == 1 }
    pages.talk.leaveApp()
    try await until("the page knows that it listens") { try await isLast("", true, in: pages) }
  }

  /// The page says nothing of such a loss, only again that it is there.
  func testAShortLossDoesNotStopThePhone() async throws {
    let pages = try await open()
    try await openChat(in: pages)
    try await until("the phone listens") { ear.isListening }
    try await run("say('ready')", in: pages)
    try await until("the page has heard again what the app can do") {
      try await heard(by: pages).filter { $0["listens"] == nil }.count == 2
    }
    XCTAssertTrue(ear.isListening)
  }

  func testThePhoneStopsWhenThePageHasGone() async throws {
    let pages = try await open()
    try await openChat(in: pages)
    try await until("the phone listens") { ear.isListening }
    try await run("location.reload()", in: pages)
    try await until("the phone has stopped") { !ear.isListening }
  }

  func testThePhoneStopsWhenNobodySpeaks() async throws {
    let patience = Talk.Patience(afterWord: .milliseconds(300), inAll: .seconds(60))
    let pages = try await open(patience: patience)
    try await openChat(in: pages)
    for words in ["Turn", "Turn both", "Turn both off"] {
      try await Task.sleep(for: .milliseconds(200))
      ear.say(words)
    }
    try await until("the page has them all") { try await isLast("Turn both off", true, in: pages) }
    try await until("the page knows the end") { try await isLast("", false, in: pages) }
    XCTAssertFalse(ear.isListening)
  }

  func testThePhoneNeverListensForLong() async throws {
    let patience = Talk.Patience(afterWord: .seconds(60), inAll: .milliseconds(200))
    let pages = try await open(patience: patience)
    try await openChat(in: pages)
    try await until("the page knows the end") { try await isLast("", false, in: pages) }
    XCTAssertFalse(ear.isListening)
  }

  func testAPersonReadsWhyThePhoneDoesNotListen() async throws {
    let pages = try await open(MadeUpEar(trouble: .notAllowed))
    try await openChat(in: pages)
    try await until("the page knows the end") { try await isLast("", false, in: pages) }
    XCTAssertEqual(pages.talk.trouble, .notAllowed)
  }

  func testThePageKnowsWhatThisDeviceCanDo() async throws {
    for canListen in [true, false] {
      let pages = try await open(MadeUpEar(canListen: canListen))
      let known = try await heard(by: pages).first?["words"] as? [String] ?? []
      // Nobody can trust a Mac yet. So it has no camera.
      let not: [FromPage] = canListen ? [.houses, .camera] : [.houses, .camera, .listen]
      XCTAssertEqual(known, FromPage.allCases.filter { !not.contains($0) }.map(\.rawValue))
    }
  }
}
