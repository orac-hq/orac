import XCTest

@testable import Orac

final class AddressTests: XCTestCase {
  func testAPersonTypesAsLittleAsPossible() {
    let typed = [
      "orac.example": "http://orac.example:4650/",
      " 192.0.2.7 ": "http://192.0.2.7:4650/",
      "orac.example:80": "http://orac.example:80/",
      "[2001:db8::7]": "http://[2001:db8::7]:4650/",
    ]
    for (typed, url) in typed { XCTAssertEqual(Address(typed: typed)?.url.absoluteString, url) }
  }

  func testAWholeAddressCountsAsItIs() {
    let typed = [
      "https://orac.example": "https://orac.example/",
      "http://orac.example:4650/rooms?a=b#c": "http://orac.example:4650/",
      "http://ana:secret@orac.example/": "http://orac.example/",
    ]
    for (typed, url) in typed { XCTAssertEqual(Address(typed: typed)?.url.absoluteString, url) }
  }

  func testAPublicNameCanAlsoBeBehindHttps() {
    let typed = [
      "orac.example": ["https://orac.example/", "http://orac.example:4650/"],
      " orac.example:8443 ": ["https://orac.example:8443/", "http://orac.example:8443/"],
    ]
    for (typed, urls) in typed { XCTAssertEqual(all(typed), urls) }
    for (typed, url) in [
      // At home, Orac has no https.
      "orac": "http://orac:4650/", "orac.local": "http://orac.local:4650/",
      "192.168.77.5": "http://192.168.77.5:4650/",
      // And a whole address counts as it is.
      "http://orac.example": "http://orac.example/",
      "https://orac.example": "https://orac.example/",
    ] { XCTAssertEqual(all(typed), [url]) }
    XCTAssertEqual(all("my house"), [])
  }

  private func all(_ typed: String) -> [String] {
    Address.all(typed: typed).map(\.url.absoluteString)
  }

  func testAllElseIsNoAddress() {
    for typed in ["", " ", "my house", "http://", "file:///etc", "orac://orac.example", "a:b"] {
      XCTAssertNil(Address(typed: typed), typed)
    }
  }

  /// The system also reads a number that has another form.
  func testANumberCountsAsTheOneThatTheSystemReads() {
    XCTAssertEqual(Address(typed: "http://3232255237")?.isAtHome, true)
    XCTAssertEqual(Address(typed: "http://3405803783")?.isAtHome, false)
  }

  func testThePagesAtAnAddressHaveOneOrigin() throws {
    let address = try XCTUnwrap(Address(typed: "https://orac.example"))
    let same = ["https://orac.example/rooms", "https://ORAC.example:443/"]
    let others = [
      "http://orac.example/", "https://orac.example:4650/", "https://orac.example.evil.example/",
      "https://orac.example@evil.example/",
    ]
    for url in same { XCTAssertEqual(Origin(try XCTUnwrap(URL(string: url))), address.origin, url) }
    for url in others {
      XCTAssertNotEqual(Origin(try XCTUnwrap(URL(string: url))), address.origin, url)
    }
  }
}
