import XCTest

@testable import Orac

final class SilenceTests: XCTestCase {
  func testAHouseThatHasAnsweredBeforeComesBackByItself() {
    let says: [(Pages.Stage, Silence)] = [
      (.opening, .nothing), (.open, .nothing), (.reconnecting, .reconnecting), (.down, .down),
    ]
    for (stage, silence) in says { XCTAssertEqual(Silence(stage, isKnown: true), silence) }
  }

  func testAPersonCanCorrectAnAddressThatHasNeverAnswered() {
    let says: [(Pages.Stage, Silence)] = [
      (.opening, .address(isWrong: false)), (.open, .nothing),
      (.reconnecting, .address(isWrong: true)), (.down, .address(isWrong: true)),
    ]
    for (stage, silence) in says { XCTAssertEqual(Silence(stage, isKnown: false), silence) }
  }

  func testAPersonWhoLeavesAHouseTypesAnotherAddress() {
    for isKnown in [true, false] {
      XCTAssertEqual(Silence(.nowhere, isKnown: isKnown), .address(isWrong: false))
    }
  }
}
