import XCTest

@testable import Orac

/// A person types a public name, eg `orac.example.org`, with no `https://` in front.
@MainActor
final class PublicNameTests: MadeUpWayTests {
  private let (secure, own) = ("https://orac.house.example/", "http://orac.house.example:4650/")

  func testAHouseBehindHttpsIsFoundWithNoHttpsInFront() async throws {
    try await assertThatItIsFound(at: secure, withHousesAt: [secure])
  }

  func testAHouseAtThePortOfOracIsFoundToo() async throws {
    try await assertThatItIsFound(at: own, withHousesAt: [own])
  }

  /// Nobody on the way can read or change what goes over https.
  func testWhenBothAnswerHttpsCounts() async throws {
    try await assertThatItIsFound(at: secure, withHousesAt: [own, secure])
  }

  private func assertThatItIsFound(
    at address: String, withHousesAt places: Set<String>
  ) async throws {
    MadeUpLine.houses = places
    let way = way(line: MadeUpLine.session)
    way.open(typed: "orac.house.example")
    try await until("a house has answered") { way.pages.address != nil }
    XCTAssertEqual(way.pages.address?.url.absoluteString, address)
  }
}

/// It answers for houses with a public name, so nothing goes to the internet. A test cannot
/// have a real one behind https: the system takes no certificate that a test has made.
private final class MadeUpLine: URLProtocol {
  nonisolated(unsafe) static var houses: Set<String> = []

  static var session: URLSession {
    let settings = URLSessionConfiguration.ephemeral
    settings.protocolClasses = [MadeUpLine.self]
    return URLSession(configuration: settings)
  }

  override static func canInit(with _: URLRequest) -> Bool { true }
  override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}

  override func startLoading() {
    guard let url = request.url,
      Self.houses.contains(where: { url.absoluteString == $0 + "app/house" })
    else {
      client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
      return
    }
    let said = Data(#"{"id": "home", "name": "Home"}"#.utf8)
    client?.urlProtocol(
      self,
      didReceive: URLResponse(
        url: url, mimeType: "application/json", expectedContentLength: said.count,
        textEncodingName: nil), cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: said)
    client?.urlProtocolDidFinishLoading(self)
  }
}
