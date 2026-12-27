import SwiftUI
import XCTest

@testable import Orac

/// The app's window on a Mac, with a made-up Orac. The person at this Mac never
/// sees it, and it never takes their keyboard.
@MainActor
final class MacTests: MadeUpWayTests {
  private var window = NSWindow()
  private lazy var wayHome = way()
  private var pages: Pages { wayHome.pages }

  override func setUp() async throws {
    try await super.setUp()
    let home = try await place("home")
    houses.opened(home.house)
    window = NSWindow(
      contentRect: .init(x: 0, y: 0, width: 800, height: 526),
      styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    // AppKit gives a click only to a window that is there.
    (window.alphaValue, window.ignoresMouseEvents) = (0, true)
    window.orderBack(nil)
    addTeardownBlock { @MainActor [window] in window.close() }
    window.contentView = NSHostingView(rootView: HouseView(way: wayHome))
    wayHome.wake()
    try await untilOpen(home.house, in: wayHome)
    try await pages.view.evaluateJavaScript(
      """
      window.heard = []
      addEventListener("keydown", ({code}) => heard.push(code))
      addEventListener("click", () => heard.push("click"))
      null
      """)
  }

  private func heard(_ words: [String]) async throws {
    try await until("the page has heard \(words)") {
      try await pages.view.evaluateJavaScript("heard") as? [String] == words
    }
  }

  /// A key of the keyboard goes down, by its code and its letter.
  private func push(_ code: UInt16, _ letter: Int) async throws {
    try await until("the page has the keyboard") { window.firstResponder === pages.view }
    let letters = try String(XCTUnwrap(UnicodeScalar(letter)))
    let event = NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
      windowNumber: window.windowNumber, context: nil, characters: letters,
      charactersIgnoringModifiers: letters, isARepeat: false, keyCode: code)
    window.sendEvent(try XCTUnwrap(event))
  }

  func testThePageHearsTheKeysOfTheKeyboardBeforeAnyClick() async throws {
    let keys: [(UInt16, Int)] = [
      (126, NSUpArrowFunctionKey), (125, NSDownArrowFunctionKey), (123, NSLeftArrowFunctionKey),
      (124, NSRightArrowFunctionKey), (36, NSCarriageReturnCharacter), (53, 0x1b),
    ]
    for (code, letter) in keys { try await push(code, letter) }
    try await heard(["ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight", "Enter", "Escape"])
  }

  /// Else the letters of an address push the keys of the remote behind the list.
  func testThePageHearsNoKeyWhileTheListOfTheHousesIsOverIt() async throws {
    try await openAndCloseTheList()
    try await push(36, NSCarriageReturnCharacter)
    try await heard(["Enter"])
  }

  /// When a Mac has much to do, a page and the list can come and go before the window is
  /// drawn once. This one is drawn only when the test is over.
  func testThePageHasTheKeyboardAgainAlsoWhenTheWindowIsNotDrawn() async throws {
    let home = try XCTUnwrap(wayHome.house)
    CATransaction.begin()
    defer { CATransaction.commit() }
    pages.open(home.address, of: home.id)
    try await untilOpen(home, in: wayHome)
    try await openAndCloseTheList()
  }

  private func openAndCloseTheList() async throws {
    try await until("the page has the keyboard") { window.firstResponder === pages.view }
    wayHome.showList()
    try await until("the page has given it back") { window.firstResponder !== pages.view }
    wayHome.choose(try XCTUnwrap(wayHome.house))
    try await until("the page has it again") { window.firstResponder === pages.view }
  }

  func testTabLeadsToEachKeyOfThePage() async throws {
    try await pages.view.evaluateJavaScript(
      """
      document.body.innerHTML = '<button id="files">Files</button><a id="site" href="/">Tides</a>'
      null
      """)
    for id in ["files", "site"] {
      try await push(48, NSTabCharacter)
      try await until("Tab is at \(id)") {
        try await pages.view.evaluateJavaScript("document.activeElement.id") as? String == id
      }
    }
  }

  /// Else the first click would only bring the app to the front.
  func testOneClickPushesAKeyWhileAnotherAppIsInFront() async throws {
    XCTAssertFalse(NSApp.isActive)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      let event = NSEvent.mouseEvent(
        with: type, location: .init(x: 400, y: 200), modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
        pressure: 1)
      window.sendEvent(try XCTUnwrap(event))
    }
    try await heard(["click"])
  }

  func testThePageBeginsBelowTheButtonsOfTheWindow() async throws {
    let free = window.contentLayoutRect.height
    XCTAssertLessThan(free, window.frame.height)
    try await until("the page has the rest of the window") {
      try await pages.view.evaluateJavaScript("innerHeight") as? CGFloat == free
    }
  }
}
