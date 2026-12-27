import XCTest

@testable import Orac

/// Where a link of a page leads. `PagesTests` has a real page and a real push for some of them.
final class LeadTests: XCTestCase {
  private let rooms = "http://orac.example:4650/rooms"
  private let trust = "com.geodica.orac://trust?house=home&code=secret"
  private let causes: [Lead.Cause] = [.link, .form, .itself]
  private let frames: [Lead.Frame?] = [.whole, .part, nil]

  func testAPageOfTheHouseStaysInTheApp() throws {
    for cause in causes {
      XCTAssertEqual(try lead(rooms, by: cause, in: .whole), .page)
      XCTAssertEqual(try lead(rooms, by: cause, in: .part), .part)
    }
  }

  func testAPushThatLeadsToAnotherPlaceOpensInTheBrowser() throws {
    let others = [
      "https://elsewhere.example/a", "https://orac.example:4650/", "http://orac.example/",
    ]
    for (other, frame) in others.flatMap({ other in frames.map { (other, $0) } }) {
      XCTAssertEqual(try lead(other, by: .link, in: frame), .browser(try url(other)))
      XCTAssertEqual(try lead(other, by: .form, in: frame), .browser(try url(other)))
    }
  }

  func testAPushForANewWindowOpensInTheBrowser() throws {
    XCTAssertEqual(try lead(rooms, by: .link, in: nil), .browser(try url(rooms)))
  }

  func testAPageThatAsksByItselfNeverLeavesTheHouse() throws {
    XCTAssertEqual(try lead(rooms, by: .itself, in: nil), .nowhere)
    for frame in frames {
      XCTAssertEqual(try lead("https://elsewhere.example/", by: .itself, in: frame), .nowhere)
    }
  }

  func testWhatIsNoWebPageLeadsNowhere() throws {
    for link in ["file:///etc/hosts", "shortcuts://run", "about:blank"] {
      XCTAssertEqual(try lead(link, by: .link, in: .whole), .nowhere, link)
    }
    XCTAssertEqual(Lead(to: nil, by: .link, in: .whole, home: nil), .nowhere)
  }

  func testOnlyAPushOnTheLinkMakesATrustedPhone() throws {
    let link = try XCTUnwrap(TrustLink(try url(trust)))
    for frame in frames {
      XCTAssertEqual(try lead(trust, by: .link, in: frame), .trust(link))
      XCTAssertEqual(try lead(trust, by: .form, in: frame), .nowhere)
      XCTAssertEqual(try lead(trust, by: .itself, in: frame), .nowhere)
    }
  }

  /// Before the first house, the app has no address.
  func testNoPageIsOneOfTheHouseWhileNobodyKnowsWhereItIs() throws {
    XCTAssertEqual(Lead(to: try url(rooms), by: .itself, in: .whole, home: nil), .nowhere)
  }

  private func lead(_ link: String, by cause: Lead.Cause, in frame: Lead.Frame?) throws -> Lead {
    Lead(to: try url(link), by: cause, in: frame, home: Origin(try url(rooms)))
  }

  private func url(_ words: String) throws -> URL { try XCTUnwrap(URL(string: words)) }
}
