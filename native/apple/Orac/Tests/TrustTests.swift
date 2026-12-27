import CryptoKit
import LocalAuthentication
import XCTest

@testable import Orac

/// A phone gets the trust of a house. The Oracs are made up, and so is the key: it
/// asks nobody for their face.
@MainActor
final class TrustTests: XCTestCase {
  private static let code = "4_hLTSPPw4PsbJHCAmosiQ"
  private let key = P256.Signing.PrivateKey()
  private var memory = UserDefaults()
  private lazy var houses = Houses(memory: memory)
  private var opened: [House] = []

  override func setUp() async throws {
    let name = UUID().uuidString
    memory = try XCTUnwrap(UserDefaults(suiteName: name))
    addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
  }

  /// `no` is what the phone says instead of a key.
  private func trust(forHouse: Duration = .seconds(60), no: LAError.Code? = nil) -> Trust {
    let trust = Trust(
      houses: houses, patience: .init(forHouse: forHouse, betweenRounds: .milliseconds(20))
    ) { [key] _ in
      if let no { throw LAError(no) }
      return PhoneKey(open: key.publicKey.x963Representation, sealed: Data("sealed".utf8)) {
        try key.signature(for: $0).derRepresentation
      }
    }
    trust.open = { [weak self] in self?.opened.append($0) }
    addTeardownBlock { @MainActor in trust.pause() }
    return trust
  }

  /// The link of a house, as its QR code has it.
  private func link(to house: String, at address: Address? = nil) throws -> TrustLink {
    var link = URLComponents()
    (link.scheme, link.host) = ("com.geodica.orac.test", "trust")
    let place = address?.origin.map { "\($0.host):\($0.port)" }
    link.queryItems = [
      .init(name: "house", value: house), .init(name: "code", value: Self.code),
    ]
    if let place { link.queryItems?.append(.init(name: "at", value: place)) }
    return try XCTUnwrap(TrustLink(try XCTUnwrap(link.url)))
  }

  private func follow(_ link: TrustLink, in trust: Trust) async throws {
    trust.follow(link)
    try await until("the app asks") { trust.isAsking }
  }

  private static func says(_ id: String) -> MadeUpOrac.Answer { .json(#"{"phone": "\#(id)"}"#) }

  func testAPhoneGetsTheTrustOfTheHouseInTheLink() async throws {
    let home = try await place("home")
    home.orac.answer("/app/trust", Self.says("anna"))
    let trust = trust()
    try await follow(try link(to: "home", at: home.house.address), in: trust)
    XCTAssertEqual(trust.house, home.house)
    XCTAssertEqual(home.orac.asked, ["/app/house"])

    await trust.answer(true)?.value
    XCTAssertNil(trust.trouble)
    XCTAssertEqual(opened, [home.house])
    XCTAssertEqual(houses.all, [home.house])
    XCTAssertEqual(houses.trust(of: "home"), .init(phone: "anna", key: Data("sealed".utf8)))
  }

  func testTheHouseGetsAKeyWithItsProofAndNotTheCode() async throws {
    let home = try await place("home")
    home.orac.answer("/app/trust", Self.says("anna"))
    let trust = trust()
    try await follow(try link(to: "home", at: home.house.address), in: trust)
    await trust.answer(true)?.value

    let request = try XCTUnwrap(try home.orac.pushes.first)
    let open = key.publicKey.x963Representation.base64EncodedString()
    let words = Data("orac trust 1\nhome\n\(open)\n".utf8)
    let proof = HMAC<SHA256>.authenticationCode(
      for: words, using: SymmetricKey(data: Data(Self.code.utf8)))
    XCTAssertEqual(Set(request.keys), ["house", "key", "proof", "signature"])
    XCTAssertEqual(request["house"], "home")
    XCTAssertEqual(request["key"], open)
    XCTAssertEqual(request["proof"], Data(proof).base64EncodedString())
    let signature = try XCTUnwrap(request["signature"].flatMap { Data(base64Encoded: $0) })
    XCTAssertTrue(
      key.publicKey.isValidSignature(try .init(derRepresentation: signature), for: words))
  }

  func testAPersonWhoSaysNoSendsNothing() async throws {
    let home = try await place("home")
    let trust = trust()
    try await follow(try link(to: "home", at: home.house.address), in: trust)
    XCTAssertNil(trust.answer(false))
    // The answer counts once.
    XCTAssertNil(trust.answer(true))
    XCTAssertFalse(trust.isAsking)
    XCTAssertEqual(home.orac.asked, ["/app/house"])
    XCTAssertEqual(houses.all, [])
  }

  func testAHouseThatHasJustAnsweredNeedsNoAddress() async throws {
    let home = try await place("home")
    let trust = trust()
    trust.found = { [home.house] }
    try await follow(try link(to: "home"), in: trust)
    XCTAssertEqual(trust.house, home.house)
  }

  /// Each web page can make such a link.
  func testALinkLeadsNobodyAwayFromAHouseThatTheyKnow() async throws {
    let (home, stranger) = (try await place("home"), try await place("home"))
    houses.opened(home.house)
    let trust = trust()
    try await follow(try link(to: "home", at: stranger.house.address), in: trust)
    XCTAssertEqual(trust.house, home.house)
    XCTAssertEqual(stranger.orac.asked, [])
  }

  /// Else the next start would open it at its number, and at Orac's own port nobody is
  /// signed in there.
  func testAHouseThatAPersonKnowsKeepsItsAddress() async throws {
    let home = try await place("home")
    home.orac.answer("/app/trust", Self.says("anna"))
    let name = try XCTUnwrap(Address(typed: "localhost:\(home.port)"))
    let known = House(about: home.house.about, address: name)
    houses.opened(known)
    let trust = trust()
    trust.found = { [home.house] }
    try await follow(try link(to: "home"), in: trust)
    await trust.answer(true)?.value
    XCTAssertEqual(houses.trust(of: "home")?.phone, "anna")
    XCTAssertEqual(houses.all, [known])
  }

  func testAHouseThatHasMovedIsAtItsNewAddress() async throws {
    let (before, home) = (try await place("home"), try await place("home"))
    before.orac.stop()
    houses.opened(before.house)
    let trust = trust()
    trust.found = { [home.house] }
    try await follow(try link(to: "home"), in: trust)
    XCTAssertEqual(trust.house, home.house)
  }

  func testAnotherHouseAtTheAddressIsNoAnswer() async throws {
    let beach = try await place("beach")
    let trust = trust(forHouse: .milliseconds(100))
    trust.follow(try link(to: "home", at: beach.house.address))
    try await until("the app gives up") { trust.trouble == .noAnswer }
    XCTAssertFalse(trust.isAsking)
    XCTAssertFalse(trust.isLooking)
  }

  /// Eg while Apple asks if the app can use the home network.
  func testTheTimeStandsStillWhileSomethingIsInFrontOfTheApp() async throws {
    let home = try await place("home")
    home.orac.answer("/app/house", .status(500))
    let trust = trust(forHouse: .milliseconds(200))
    trust.follow(try link(to: "home", at: home.house.address))
    trust.pause()
    try await Task.sleep(for: .milliseconds(500))
    XCTAssertTrue(trust.isLooking)
    XCTAssertNil(trust.trouble)

    home.orac.answer("/app/house", .house("home"))
    trust.wake()
    try await until("the app asks") { trust.isAsking }
  }

  /// The question can stay on the screen while the person takes the phone elsewhere.
  func testAnotherHouseThatIsThereByNowHearsNothing() async throws {
    let home = try await place("home")
    home.orac.answer("/app/house", .house("home"), .house("beach"))
    let trust = trust()
    try await follow(try link(to: "home", at: home.house.address), in: trust)
    await trust.answer(true)?.value
    XCTAssertEqual(trust.trouble, .noAnswer)
    XCTAssertEqual(try home.orac.pushes, [])
    XCTAssertNil(houses.trust(of: "home"))
    XCTAssertEqual(opened, [])
  }

  func testAPersonReadsWhyItDidNotWork() async throws {
    let home = try await place("home")
    let noes: [(MadeUpOrac.Answer, Trust.Trouble)] = [
      (.json(#"{"error": "code"}"#, status: 403), .code),
      (.json(#"{"error": "used"}"#, status: 403), .used),
      (.json(#"{"error": "kept"}"#, status: 503), .kept),
      (.json(#"{"error": "a new word"}"#, status: 403), .other), (.status(404), .noAnswer),
    ]
    for (answer, trouble) in noes {
      home.orac.answer("/app/trust", answer)
      let trust = trust()
      try await follow(try link(to: "home", at: home.house.address), in: trust)
      await trust.answer(true)?.value
      XCTAssertEqual(trust.trouble, trouble)
    }
    XCTAssertNil(houses.trust(of: "home"))
    XCTAssertEqual(opened, [])
  }

  func testAPhoneAsksOnceMoreWhenTheAnswerGotLost() async throws {
    let home = try await place("home")
    home.orac.answer("/app/trust", .status(500), Self.says("anna"))
    let trust = trust()
    try await follow(try link(to: "home", at: home.house.address), in: trust)
    await trust.answer(true)?.value
    XCTAssertEqual(houses.trust(of: "home")?.phone, "anna")
    let requests = try home.orac.pushes
    XCTAssertEqual(requests, [requests[0], requests[0]])
  }

  func testAPhoneWithoutAPasscodeCannotHaveAKey() async throws {
    let home = try await place("home")
    let trust = trust(no: .passcodeNotSet)
    try await follow(try link(to: "home", at: home.house.address), in: trust)
    await trust.answer(true)?.value
    XCTAssertEqual(trust.trouble, .noPasscode)
    XCTAssertEqual(home.orac.asked, ["/app/house"])
  }

  func testAPersonWhoDoesNotShowTheirFaceReadsNothing() async throws {
    let home = try await place("home")
    let trust = trust(no: .userCancel)
    try await follow(try link(to: "home", at: home.house.address), in: trust)
    await trust.answer(true)?.value
    XCTAssertNil(trust.trouble)
    XCTAssertEqual(home.orac.asked, ["/app/house"])
  }

  func testAPhoneSaysWhichOneItWas() async throws {
    let home = try await place("home")
    houses.keep(.init(phone: "anna", key: Data()), of: home.house)
    home.orac.answer("/app/trust", Self.says("anna 2"))
    let trust = trust()
    try await follow(try link(to: "home"), in: trust)
    await trust.answer(true)?.value
    XCTAssertEqual(try home.orac.pushes.map { $0["was"] }, ["anna"])
    XCTAssertEqual(houses.trust(of: "home")?.phone, "anna 2")
  }

  func testEachHouseGetsAKeyOfItsOwn() async throws {
    let trust = Trust(houses: houses) { _ in
      let key = P256.Signing.PrivateKey()
      return PhoneKey(open: key.publicKey.x963Representation, sealed: key.rawRepresentation) {
        try key.signature(for: $0).derRepresentation
      }
    }
    let places = [try await place("home"), try await place("barn")]
    for place in places {
      place.orac.answer("/app/trust", Self.says("anna"))
      try await follow(try link(to: place.house.id, at: place.house.address), in: trust)
      await trust.answer(true)?.value
    }
    // The half that the app keeps for a house belongs to the one that this house has.
    let keys = try places.map { place in
      let kept = try XCTUnwrap(houses.trust(of: place.house.id)?.key)
      let open = try P256.Signing.PrivateKey(rawRepresentation: kept).publicKey
      XCTAssertEqual(
        try place.orac.pushes.map { $0["key"] },
        [open.x963Representation.base64EncodedString()])
      return kept
    }
    XCTAssertNotEqual(keys[0], keys[1])
  }

  func testAHouseThatAPersonForgetsTakesItsKeyAlong() async throws {
    let home = try await place("home")
    houses.keep(.init(phone: "anna", key: Data()), of: home.house)
    houses.forget(home.house)
    XCTAssertNil(houses.trust(of: "home"))
  }
}

final class TrustLinkTests: XCTestCase {
  private func link(_ words: String) throws -> TrustLink? {
    TrustLink(try XCTUnwrap(URL(string: "com.geodica.orac://" + words)))
  }

  func testALinkHasAHouseItsAddressAndACode() throws {
    let link = try XCTUnwrap(try link("trust?house=home&at=192.168.77.5%3A4651&code=secret"))
    XCTAssertEqual(link.house, "home")
    XCTAssertEqual(link.address, Address(typed: "192.168.77.5:4651"))
    XCTAssertEqual(link.code, "secret")
  }

  func testAnAddressCountsOnlyAtHome() throws {
    for at in ["web-site.example", "https%3A%2F%2Fhouse.example.ts.net"] {
      let link = try XCTUnwrap(try link("trust?house=home&at=\(at)&code=secret"), at)
      XCTAssertNil(link.address, at)
    }
  }

  func testALinkToAComputerWithThisNameIsAnotherOne() throws {
    XCTAssertNil(
      TrustLink(try XCTUnwrap(URL(string: "http://trust/?house=home&code=secret"))))
  }

  func testEachOtherLinkOnlyOpensTheApp() throws {
    let others = [
      "", "trust", "trust?house=home", "trust?code=secret", "trust?house=&code=secret",
      "open?house=home&code=secret",
    ]
    for words in others { XCTAssertNil(try link(words), words) }
  }
}
