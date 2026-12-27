import CryptoKit
import LocalAuthentication
import SwiftUI
import Synchronization
import XCTest

@testable import Orac

/// A person looks through a camera of a made-up Orac. The page of the picture is made
/// up too: it opens no line to anything.
@MainActor
final class CameraTests: XCTestCase {
  private nonisolated static let id = "home/porch/front-door"
  private static let page = """
    <script>
      const heard = []
      const offer = async channel => "offer" + (channel ? " with " + channel : "")
      const hear = async line => { heard.push(Object.keys(line)[0]) }
      const moves = () => webkit.messageHandlers.moves.postMessage(null)
    </script>
    """

  /// What the phone has said to the person each time that it wanted their face.
  private final class Faces: Sendable {
    private let reasons = Mutex<[String]>([])
    var asked: [String] { reasons.withLock { $0 } }
    func ask(for reason: String) { reasons.withLock { $0.append(reason) } }
  }

  private let faces = Faces()
  private let key = P256.Signing.PrivateKey()
  private var hasLeft = false

  /// The person has pushed the tile. `no` is what the phone says instead of the key.
  private func look(
    in home: Place, phone: String? = "anna", forPicture: Duration = .seconds(60),
    no: (any Error)? = nil, page: String = CameraTests.page
  ) -> Camera {
    let trust = phone.map { Houses.Trust(phone: $0, key: Data("sealed".utf8)) }
    let camera = Camera(
      Self.id, in: home.house, trust: trust,
      patience: .init(forPicture: forPicture, betweenTries: .milliseconds(50)),
      takeKey: { [key, faces] sealed, reason in
        faces.ask(for: reason)
        if let no { throw no }
        return PhoneKey(key, sealed: sealed)
      }, makePicture: { LivePicture(page: page) })
    camera.leave = { [weak self] in self?.hasLeft = true }
    addTeardownBlock { @MainActor in camera.end() }
    camera.begin()
    return camera
  }

  /// Orac writes the order down.
  private nonisolated static func signs(
    _ verb: String, _ thing: String = id, number: String = "one", more: String = ""
  ) -> MadeUpOrac.Answer {
    .json(
      #"""
      {"signs": {"number": "\#(number)", "order": "\#(verb) \#(thing)", "name": "Front Door",
        "room": "Porch"\#(more)}}
      """#)
  }

  private static let stranger = MadeUpOrac.Answer.json(
    #"{"error": "phone", "name": "Front Door", "room": "Porch"}"#, status: 403)
  private static let alertIsOn = #"{"alert": "on"}"#
  private static let answer = #"{"answer": "an answer"}"#

  private static func no(_ why: String, _ status: Int = 403) -> MadeUpOrac.Answer {
    .json(#"{"error": "\#(why)"}"#, status: status)
  }

  /// A house whose camera answers.
  private func home(_ lines: String...) async throws -> Place {
    let home = try await place("home")
    home.orac.answer("/app/push", Self.signs("look"))
    home.orac.answer("/app/answer", .lines(lines))
    return home
  }

  private func untilAnswered(_ camera: Camera) async throws {
    try await until("the picture has the answer") {
      try await camera.picture?.view.evaluateJavaScript("typeof heard === 'object' ? heard : []")
        as? [String] ?? [] != []
    }
  }

  /// The picture shows something, and moves.
  private func untilLive(_ camera: Camera) async throws {
    try await untilAnswered(camera)
    try await camera.picture?.view.evaluateJavaScript("moves(); null")
    try await until("the person sees the picture") { camera.isLive }
  }

  private func asked(_ path: String, of home: Place) -> Int {
    home.orac.asked.count { $0 == path }
  }

  // MARK: The order

  func testAPersonSeesThePictureAfterALookAtTheirFace() async throws {
    let home = try await home(Self.alertIsOn, Self.answer)
    let camera = look(in: home)
    XCTAssertTrue(camera.isLocked)
    try await untilAnswered(camera)
    XCTAssertEqual(faces.asked, ["Front Door camera"])
    XCTAssertFalse(camera.isLocked)
    XCTAssertFalse(camera.isLive)
    XCTAssertEqual([camera.name, camera.room], ["Front Door", "Porch"])
    XCTAssertEqual(camera.alert, .on)
    try await untilLive(camera)
    XCTAssertNil(camera.trouble)
    XCTAssertEqual(
      try home.orac.pushes.first,
      ["house": "home", "id": Self.id, "by": "hand", "phone": "anna"])
  }

  /// So nobody at home can put another place for the picture into it.
  func testTheSignatureIsAlsoForTheOffer() async throws {
    let home = try await home(Self.answer)
    let camera = look(in: home)
    try await untilAnswered(camera)
    let order = try XCTUnwrap(try home.orac.pushes.last)
    XCTAssertEqual(Set(order.keys), ["house", "number", "with", "signature"])
    XCTAssertEqual([order["house"], order["number"], order["with"]], ["home", "one", "offer"])
    let offer = Data(SHA256.hash(data: Data("offer".utf8))).base64EncodedString()
    let words = Data("orac order 1\nhome\none\nlook \(Self.id)\n\(offer)\nFront Door".utf8)
    let signature = try XCTUnwrap(order["signature"].flatMap { Data(base64Encoded: $0) })
    XCTAssertTrue(
      key.publicKey.isValidSignature(try .init(derRepresentation: signature), for: words))
  }

  func testAPersonReadsTheWordCameraOnlyOnce() async throws {
    let home = try await home(Self.answer)
    home.orac.answer(
      "/app/push",
      .json(
        #"{"signs": {"number": "one", "order": "look \#(Self.id)", "name": "Study Camera"}}"#))
    let camera = look(in: home)
    try await untilAnswered(camera)
    XCTAssertEqual(faces.asked, ["Study Camera"])
    XCTAssertNil(camera.room)
  }

  func testSomeCamerasWantAChannelInTheOffer() async throws {
    let home = try await home(Self.answer)
    home.orac.answer("/app/push", Self.signs("look", more: #", "channel": "data""#))
    let camera = look(in: home)
    try await untilAnswered(camera)
    XCTAssertEqual(try home.orac.pushes.last?["with"], "offer with data")
  }

  /// Else its signature would stand below nothing.
  func testAPhoneThatMakesNoOfferSignsNoOrder() async throws {
    let home = try await home(Self.answer)
    let camera = look(in: home, page: "<script>const offer = async () => null</script>")
    try await until("the person reads it") { camera.trouble == .noAnswer }
    XCTAssertEqual(asked("/app/answer", of: home), 0)
  }

  /// Else a person would open the front door, and think that they look at it.
  func testThePhoneSignsNoOtherOrder() async throws {
    for order in [Self.signs("unlock"), Self.signs("look", "home/study/camera")] {
      let home = try await home(Self.answer)
      home.orac.answer("/app/push", order)
      let camera = look(in: home)
      try await until("the person reads it") { camera.trouble == .noAnswer }
      XCTAssertNil(camera.name)
      XCTAssertEqual(asked("/app/answer", of: home), 0)
      camera.end()
    }
    XCTAssertEqual(faces.asked, [])
  }

  /// The person can take their time before they show their face.
  func testAnotherHouseThatIsThereByNowGetsNoSignature() async throws {
    let home = try await home(Self.answer)
    home.orac.answer("/app/house", .house("home"), .house("beach"))
    let camera = look(in: home)
    try await until("the person reads it") { camera.trouble == .noAnswer }
    XCTAssertEqual(faces.asked, ["Front Door camera"])
    XCTAssertEqual(asked("/app/answer", of: home), 0)
  }

  func testAPhoneThatIsNotTrustedAsksNobodyForTheirFace() async throws {
    let home = try await home(Self.answer)
    home.orac.answer("/app/push", Self.stranger)
    let camera = look(in: home, phone: nil)
    XCTAssertFalse(camera.isLocked)
    try await until("the person reads it") { camera.trouble == .notTrusted }
    XCTAssertEqual(camera.trouble?.words, "This Mac is not\u{a0}trusted.")
    XCTAssertEqual([camera.name, camera.room], ["Front Door", "Porch"])
    XCTAssertEqual(try home.orac.pushes, [["house": "home", "id": Self.id, "by": "hand"]])
    XCTAssertEqual(faces.asked, [])
    // The app does not ask for it again.
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertEqual(asked("/app/push", of: home), 1)
  }

  func testAPersonWhoDoesNotShowTheirFaceIsBackInTheRoom() async throws {
    let home = try await home(Self.answer)
    let camera = look(in: home, no: LAError(.userCancel))
    try await until("the page goes") { hasLeft }
    XCTAssertNil(camera.trouble)
    XCTAssertEqual(asked("/app/answer", of: home), 0)
  }

  /// Eg after somebody has turned the passcode of the phone off, or when Orac has got
  /// an old list of the phones back.
  func testAKeyThatDoesNotWorkAnyMoreIsNotTrusted() async throws {
    let home = try await home(Self.answer)
    let camera = look(in: home, no: LAError(.passcodeNotSet))
    try await until("the person reads it") { camera.trouble == .notTrusted }

    home.orac.answer("/app/answer", Self.no("signature"))
    let other = look(in: home)
    try await until("the person reads it too") { other.trouble == .notTrusted }
    XCTAssertFalse(hasLeft)
  }

  /// A person can need longer for their face than the number works.
  func testANumberThatIsTooOldSaysNothing() async throws {
    let home = try await home(Self.answer)
    home.orac.answer("/app/push", Self.signs("look"), Self.signs("look", number: "two"))
    home.orac.answer("/app/answer", Self.no("number"), .lines([Self.answer]))
    let camera = look(in: home)
    try await untilAnswered(camera)
    XCTAssertNil(camera.trouble)
    XCTAssertEqual(try home.orac.pushes.compactMap { $0["number"] }, ["one", "two"])
    XCTAssertEqual(faces.asked.count, 1)
  }

  // MARK: The picture

  func testACameraThatDoesNotAnswerIsAskedAgainWithNoSecondLook() async throws {
    let home = try await home()
    home.orac.answer("/app/answer", Self.no("camera", 503), .lines([Self.answer]))
    let camera = look(in: home)
    try await until("the person reads it") { camera.trouble == .noAnswer }
    XCTAssertEqual(camera.trouble?.words, "Not answering.")
    try await untilLive(camera)
    XCTAssertNil(camera.trouble)
    XCTAssertEqual(faces.asked.count, 1)
  }

  func testAPersonReadsWhenACameraTakesItsTime() async throws {
    let home = try await home()
    let camera = look(in: home, forPicture: .seconds(1))
    try await until("the person reads it") { camera.trouble == .noAnswer }
    // The camera can still answer.
    XCTAssertEqual([asked("/app/answer", of: home), home.orac.open], [1, 1])
    home.orac.say(Self.answer)
    try await untilLive(camera)
    XCTAssertEqual(asked("/app/answer", of: home), 1)
  }

  /// Eg when the Wi-Fi for guests keeps the phone and the camera apart.
  func testACameraThatSendsNothingIsAskedAgain() async throws {
    let home = try await home(Self.alertIsOn, Self.answer)
    let camera = look(in: home, forPicture: .milliseconds(200))
    try await until("the person reads it") { camera.trouble == .noPicture }
    XCTAssertEqual(camera.trouble?.words, "No picture.")
    XCTAssertEqual(camera.alert, .on)
    try await until("the app asks again") { asked("/app/answer", of: home) > 1 }
    try await until("the old line has gone") { home.orac.open == 1 }
    XCTAssertEqual(faces.asked.count, 1)
  }

  /// Nobody shall take an old picture for the present.
  func testAPictureThatStandsStillGoes() async throws {
    let home = try await home(Self.answer)
    let camera = look(in: home, forPicture: .seconds(1))
    try await untilLive(camera)
    try await until("the picture goes") { !camera.isLive }
    XCTAssertEqual(camera.trouble, .noPicture)
  }

  func testAPictureComesBackAfterOracHasStartedAgain() async throws {
    let home = try await home(Self.answer)
    let camera = look(in: home)
    try await untilLive(camera)
    home.orac.hangUp()
    try await until("the picture goes") { !camera.isLive }
    XCTAssertEqual(camera.trouble, .noAnswer)
    XCTAssertNil(camera.picture)
    try await untilLive(camera)
    XCTAssertEqual(faces.asked.count, 1)
  }

  func testAPhoneThatSomebodyTakesOffTheListLosesThePicture() async throws {
    let home = try await home(Self.alertIsOn, Self.answer)
    let camera = look(in: home)
    try await untilLive(camera)
    home.orac.answer("/app/push", Self.stranger)
    home.orac.hangUp()
    try await until("the person reads it") { camera.trouble == .notTrusted }
    XCTAssertFalse(camera.isLive)
    XCTAssertNil(camera.alert)
  }

  func testThePictureEndsWhenThePersonLeaves() async throws {
    let home = try await home(Self.answer)
    let camera = look(in: home)
    try await untilLive(camera)
    XCTAssertEqual(home.orac.open, 1)
    camera.end()
    try await until("the line has gone") { home.orac.open == 0 }
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertEqual(asked("/app/answer", of: home), 1)
  }

  func testVoiceOverReadsThePage() async throws {
    setVoiceOver(true)
    defer { setVoiceOver(false) }
    let home = try await home(Self.alertIsOn, Self.answer)
    let camera = look(in: home)
    let window = NSHostingView(rootView: CameraView(camera: camera))
    window.frame = NSRect(x: 0, y: 0, width: 402, height: 874)
    let page = "Front Door, Porch, back to the devices"
    try await untilAnswered(camera)
    try await until("it has no picture yet") { words(on: window) == [page, "Alert on motion: On"] }
    try await untilLive(camera)
    try await until("it has one") {
      words(on: window) == [page, "Front Door camera", "Alert on motion: On"]
    }
    home.orac.answer("/app/answer", Self.no("camera", 503))
    home.orac.hangUp()
    try await until("the picture has gone") {
      words(on: window) == [page, "Not answering.", "Alert on motion: On"]
    }
  }

  private func words(on window: NSView) -> [String] {
    window.layoutSubtreeIfNeeded()
    return read(window).compactMap { part in
      let words = [part.accessibilityLabel?(), part.accessibilityValue?() as Any? as? String]
        .compactMap(\.self).filter { !$0.isEmpty }
      return words.isEmpty ? nil : words.joined(separator: ": ")
    }
  }

  // MARK: The alert

  func testAPersonTurnsTheAlertOffWithNoSecondLook() async throws {
    let home = try await home(Self.alertIsOn, Self.answer)
    let camera = look(in: home)
    try await untilAnswered(camera)
    home.orac.answer("/app/push", Self.signs("alert-off", number: "two"))
    home.orac.answer("/app/answer", .json(#"{"alert": "off"}"#))
    camera.pushAlert()
    XCTAssertEqual(camera.alert, .changing)
    // A second push does nothing before the first one has an answer.
    camera.pushAlert()
    try await until("the alert is off") { camera.alert == .off }
    let (push, order) = (try home.orac.pushes[2], try home.orac.pushes[3])
    XCTAssertEqual(
      push, ["house": "home", "id": Self.id, "by": "hand", "phone": "anna", "turn": "off"])
    XCTAssertEqual(Set(order.keys), ["house", "number", "signature"])
    XCTAssertEqual(order["number"], "two")
    XCTAssertEqual(faces.asked.count, 1)
  }

  func testAnAlertThatDoesNotGoOnSaysSo() async throws {
    let home = try await home(#"{"alert": "off"}"#, Self.answer)
    let camera = look(in: home)
    try await untilAnswered(camera)
    home.orac.answer("/app/push", Self.signs("alert-off"), Self.signs("alert-on"))
    home.orac.answer("/app/answer", .status(500))
    // The house has written down the opposite. The phone does not sign that.
    camera.pushAlert()
    try await until("the person sees it") { camera.alert == .failed }
    XCTAssertEqual(asked("/app/answer", of: home), 1)
    camera.pushAlert()
    try await until("the person sees it again") { camera.alert == .failed }
    XCTAssertEqual(asked("/app/answer", of: home), 2)
    home.orac.say(Self.alertIsOn)
    try await until("the alert is on") { camera.alert == .on }
  }

  func testANoToThePushOfTheAlertCountsAtOnce() async throws {
    let home = try await home(Self.alertIsOn, Self.answer)
    let camera = look(in: home)
    try await untilAnswered(camera)
    home.orac.answer("/app/push", Self.signs("alert-off"))
    // The line stays open.
    home.orac.answer("/app/answer", .lines([#"{"error": "signature"}"#]))
    camera.pushAlert()
    try await until("the person sees it") { camera.alert == .failed }
  }

  func testThePushAfterAFailureWantsTheSameAgain() async throws {
    let home = try await home(Self.alertIsOn, Self.answer)
    let camera = look(in: home)
    try await untilAnswered(camera)
    home.orac.answer("/app/push", Self.signs("alert-off"))
    home.orac.answer("/app/answer", .status(500), .json(#"{"alert": "off"}"#))
    camera.pushAlert()
    try await until("the person sees it") { camera.alert == .failed }
    camera.pushAlert()
    try await until("the alert is off") { camera.alert == .off }
    XCTAssertEqual(try home.orac.pushes.compactMap { $0["turn"] }, ["off", "off"])
  }

  func testACameraWithNoAlertHasNoKeyForIt() async throws {
    let home = try await home(Self.answer)
    let camera = look(in: home)
    try await untilAnswered(camera)
    XCTAssertNil(camera.alert)
    camera.pushAlert()
    XCTAssertNil(camera.alert)
  }
}

/// The page of the picture itself, as far as it needs no camera.
@MainActor
final class LivePictureTests: XCTestCase {
  func testTheMadeUpHouseHasAPictureThatMoves() async throws {
    let picture = LivePicture()
    var moves = 0
    picture.moves = { moves += 1 }
    try await until("the page is there") {
      try await picture.view.evaluateJavaScript("typeof hear") as? String == "function"
    }
    XCTAssertEqual(moves, 0)
    picture.hear(#"{"made-up": true}"#)
    try await until("the picture moves") { moves > 1 }
    let words = try await picture.view.evaluateJavaScript(
      "document.querySelector('text').textContent")
    XCTAssertTrue((words as? String)?.hasPrefix("Made-up house ") == true)
  }

  /// A camera can go on sending until this device closes its line to it, and Orac cannot
  /// close that one. The line belongs to the page, so the page has to go.
  func testTheLineToTheCameraEndsWithThePicture() async throws {
    let picture = LivePicture()
    try await until("the page has its line") { try await self.hasLine(picture) }
    picture.end()
    try await until("the page has gone") { try await !self.hasLine(picture) }
  }

  private func hasLine(_ picture: LivePicture) async throws -> Bool {
    try await picture.view.evaluateJavaScript("typeof phone") as? String == "object"
  }
}

/// The sizes of the pictures that the page was drawn after.
final class CameraPlanTests: XCTestCase {
  private func plan(
    _ width: CGFloat, _ height: CGFloat, top: CGFloat = 0, bottom: CGFloat, sides: CGFloat = 0,
    hasKey: Bool = true
  ) -> [[Int]] {
    let edges = EdgeInsets(top: top, leading: sides, bottom: bottom, trailing: sides)
    let plan = CameraPlan(CGSize(width: width, height: height), edges: edges, hasKey: hasKey)
    return [plan.top, plan.picture, plan.key].compactMap(\.self).map { place in
      [place.minX, place.minY, place.width, place.height].map { Int($0.rounded()) }
    }
  }

  func testAPhone() {
    XCTAssertEqual(
      plan(402, 874, top: 62, bottom: 34),
      [[10, 62, 381, 54], [10, 124, 381, 615], [10, 749, 381, 91]])
  }

  func testAPhoneWithNoKeyForTheAlert() {
    XCTAssertEqual(
      plan(402, 874, top: 62, bottom: 34, hasKey: false),
      [[10, 62, 381, 54], [10, 124, 381, 716]])
  }

  func testAPhoneOnItsSide() {
    XCTAssertEqual(
      plan(874, 402, bottom: 21, sides: 62), [[68, 6, 42, 42], [117, 6, 688, 389]])
  }

  func testATabletThatLies() {
    XCTAssertEqual(
      plan(1180, 820, top: 24, bottom: 20), [[15, 24, 1150, 96], [15, 132, 1150, 668]])
  }

  func testATabletThatStands() {
    XCTAssertEqual(
      plan(820, 1180, top: 24, bottom: 20),
      [[13, 24, 794, 82], [13, 116, 794, 918], [13, 1047, 794, 113]])
  }
}
