import XCTest

@testable import Orac

final class HouseTests: XCTestCase {
  func testAPersonTypesAsLittleAsPossible() {
    let typed = [
      "orac.example": "http://orac.example:4650/",
      " 192.0.2.7 ": "http://192.0.2.7:4650/",
      "orac.example:80": "http://orac.example:80/",
      "[2001:db8::7]": "http://[2001:db8::7]:4650/",
    ]
    for (typed, url) in typed { XCTAssertEqual(House(typed: typed)?.url.absoluteString, url) }
  }

  func testAWholeAddressCountsAsItIs() {
    let typed = [
      "https://orac.example": "https://orac.example/",
      "http://orac.example:4650/rooms?a=b#c": "http://orac.example:4650/",
      "http://ana:secret@orac.example/": "http://orac.example/",
    ]
    for (typed, url) in typed { XCTAssertEqual(House(typed: typed)?.url.absoluteString, url) }
  }

  func testAllElseIsNoAddress() {
    for typed in ["", " ", "my house", "http://", "file:///etc", "orac://orac.example", "a:b"] {
      XCTAssertNil(House(typed: typed), typed)
    }
  }

  func testThePagesOfAHouseHaveOneOrigin() throws {
    let house = try XCTUnwrap(House(typed: "https://orac.example"))
    let same = ["https://orac.example/rooms", "https://ORAC.example:443/"]
    let others = [
      "http://orac.example/", "https://orac.example:4650/", "https://orac.example.evil.example/",
      "https://orac.example@evil.example/",
    ]
    for url in same { XCTAssertEqual(Origin(try XCTUnwrap(URL(string: url))), house.origin, url) }
    for url in others {
      XCTAssertNotEqual(Origin(try XCTUnwrap(URL(string: url))), house.origin, url)
    }
  }
}
