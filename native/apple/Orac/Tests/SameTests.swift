import SwiftUI
import XCTest

@testable import Orac

/// What the app and the pages both have must be the same in both.
final class SameTests: XCTestCase {
  private static let repo = URL(filePath: #filePath).appending(path: "../../../../..").standardized

  private func text(_ path: String) throws -> String {
    try String(contentsOf: Self.repo.appending(path: path), encoding: .utf8)
  }

  func testTheAppHasTheWordsOfThePages() throws {
    struct Words: Decodable {
      let fromThePage: [String: String]
      let fromTheApp: [String: String]
    }
    let reader = JSONDecoder()
    reader.keyDecodingStrategy = .convertFromSnakeCase
    let words = try reader.decode(Words.self, from: Data(text("assets/js/messages.json").utf8))
    XCTAssertEqual(Set(FromPage.allCases.map(\.rawValue)), Set(words.fromThePage.keys))
    XCTAssertEqual(Set(FromApp.allCases.map(\.rawValue)), Set(words.fromTheApp.keys))
  }

  func testTheAppSaysWhatAPageSaysWhenItHasLostOrac() throws {
    let lines = [Silence.reconnecting, .down].map { "\"\($0.words)\"" }.joined(separator: ", ")
    XCTAssertTrue(try text("lib/orac_web/components/screens.ex").contains("[\(lines)]"), lines)
    let seconds = Pages.Patience().beforeDown.components.seconds
    XCTAssertTrue(try text("assets/css/app.css").contains("--first: \(seconds)s;"))
  }

  func testTheAppNamesTheKeyThatLetsAPhoneIn() throws {
    let help = try XCTUnwrap(Silence.which(.closed).help)
    let key = try XCTUnwrap(help.firstMatch(of: /“(.+)”/)?.1)
    XCTAssertTrue(try text("lib/orac_web/live/let_in.ex").contains("name=\"\(key)\""), help)
  }

  func testTheAppAsksAtEachPortThatOracTakes() throws {
    let (first, last) = (Address.ports.lowerBound, Address.ports.upperBound)
    let settings = try text("config/runtime.exs")
    XCTAssertTrue(settings.contains("numbers: \(first)..\(last)"))
    // A person types no port when Orac has this one.
    XCTAssertTrue(settings.contains("do: \"\(first)\""))
  }

  func testTheAppHasTheColoursOfThePages() throws {
    let css = try text("assets/css/app.css")
    for (name, colour) in ["ink": NSColor.ink, "paper": .paper, "brick": .brick, "quiet": .quiet] {
      let parts = try XCTUnwrap(colour.usingColorSpace(.sRGB))
      let hex = [parts.redComponent, parts.greenComponent, parts.blueComponent]
        .map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined()
      XCTAssertTrue(css.contains("--color-\(name): #\(hex);"), "\(name) is #\(hex) here")
    }
  }

  func testTheIconOfTheAppIsTheIconOfThePages() throws {
    func remote(_ svg: String) -> [Substring] {
      svg.split(separator: "\n").map { $0.trimmingPrefix(while: \.isWhitespace) }
        .filter { $0.hasPrefix("<rect x=") || $0.hasPrefix("<g") || $0.hasPrefix("<circle") }
    }
    let icon = remote(try text("priv/static/images/icon.svg"))
    let app = remote(try text("native/apple/Orac/App/AppIcon.icon/Assets/remote.svg"))
    XCTAssertEqual(app, icon)
    XCTAssertTrue(app.contains { $0.hasPrefix("<circle") })
  }

  @MainActor func testTheAppWritesWithTheFontsOfThePages() {
    Font.takeFromThePages()
    let display = NSFont(name: "SpaceGroteskLight-Bold", size: 28)
    XCTAssertEqual(display?.familyName, "Space Grotesk Light")
    XCTAssertEqual(NSFont(name: "Inter", size: 18)?.familyName, "Inter")
  }
}
