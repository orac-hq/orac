import AppKit
import XCTest

@testable import Orac

extension XCTestCase {
  /// A person pushes something on the page. No window has to be there for that.
  @MainActor func push(_ pages: Pages) async throws {
    let view = pages.view
    view.frame = CGRect(x: 0, y: 0, width: 400, height: 400)
    try await view.evaluateJavaScript(
      "window.pushes = 0; addEventListener('click', () => pushes++, {once: true}); null")
    let mouse = try [NSEvent.EventType.leftMouseDown, .leftMouseUp].map { type in
      try XCTUnwrap(
        NSEvent.mouseEvent(
          with: type, location: CGPoint(x: 200, y: 200), modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
          eventNumber: 0, clickCount: 1, pressure: 1))
    }
    view.mouseDown(with: mouse[0])
    view.mouseUp(with: mouse[1])
    try await until("the page has heard the push") {
      try await view.evaluateJavaScript("pushes") as? Int == 1
    }
  }
}
