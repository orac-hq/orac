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

  /// Xcode makes a build for tests also when a person pushes Run there.
  func testTheAppHasTheNameOfThePages() throws {
    struct Page: Decodable { let name: String }
    let file = try Data(text("priv/static/app.webmanifest").utf8)
    let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
    XCTAssertEqual(name, try JSONDecoder().decode(Page.self, from: file).name)
  }

  func testTheAppSaysWhatAPageSaysWhenItHasLostOrac() throws {
    let lines = [Silence.reconnecting, .down].map { "\"\($0.words)\"" }.joined(separator: ", ")
    XCTAssertTrue(try text("lib/orac_web/components/screens.ex").contains("[\(lines)]"), lines)
    let (style, patience) = (try text("assets/css/app.css"), Pages.Patience())
    let moment = Int(patience.beforeReconnecting / .milliseconds(1))
    XCTAssertTrue(style.contains("--until-reconnecting: \(moment)ms;"))
    XCTAssertTrue(style.contains("--until-down: \(patience.beforeDown.components.seconds)s;"))
  }

  /// A page has the role of an alert only for the second line.
  func testVoiceOverSaysThatTheConnectionIsDown() {
    XCTAssertNil(Silence.reconnecting.alert)
    XCTAssertNil(Silence.looking.alert)
    XCTAssertEqual(Silence.down.alert, "The connection is down.")
    XCTAssertEqual(Silence.which(.noAnswer).alert, "No answer at this address.")
  }

  func testTheAppNamesTheKeyThatLetsAPhoneIn() throws {
    let help = try XCTUnwrap(Silence.which(.closed).help)
    let key = try XCTUnwrap(help.firstMatch(of: /“(.+)”/)?.1)
    XCTAssertTrue(try text("lib/orac_web/live/let_in.ex").contains("name=\"\(key)\""), help)
  }

  func testThePhoneAndTheMacHaveTheSameSwitch() throws {
    let file = try Data(text("native/apple/Orac/Settings.bundle/Root.plist").utf8)
    let settings = try PropertyListSerialization.propertyList(from: file, format: nil)
    let switches = (settings as? [String: [[String: Any]]])?["PreferenceSpecifiers"]
    XCTAssertEqual(switches?.map { $0["Key"] as? String }, [Talk.yes])
    // Each word of a menu on a Mac begins with a large letter.
    let names = switches?.map { ($0["Title"] as? String)?.lowercased() }
    XCTAssertEqual(names, [ToClaude.name.lowercased()])
  }

  func testTheAppLeadsToThePageOnPrivacyThatItsReadMeNames() throws {
    let page = try XCTUnwrap(Privacy.page?.absoluteString)
    XCTAssertTrue(try text("native/apple/Orac/README.md").contains("(\(page))"), page)
  }

  func testAKeySaysWhatATileSays() throws {
    let key = Key(house: "", path: "", name: "", room: "", roomPath: "", types: [])
    let states: [Key.State] = [.changing, .failed, .noAnswer]
    let tiles = try text("lib/orac_web/components/parts.ex")
    for word in states.compactMap({ Key.Now(key: key, state: $0, isAnswer: true).outcome }) {
      XCTAssertTrue(tiles.contains(word), word)
    }
  }

  func testTheAppKnowsEachStateOfAThing() throws {
    let types = try text("lib/orac/house/tile.ex") + text("lib/orac/house/device.ex")
    let states = types.matches(of: /@type state :: (.+)/).flatMap { $0.1.matches(of: /:([a-z_]+)/) }
    XCTAssertEqual(Set(states.map { String($0.1) }), Set(Key.State.allCases.map(\.rawValue)))
  }

  /// What a tile is for the app, when it is not a thing: an Off, an activity, or
  /// both.
  private var tiles: [[String]] {
    get throws {
      let keys = try text("lib/orac_web/app_keys.ex")
      let part = try XCTUnwrap(keys.firstMatch(of: /(?s)defp is\(%Tile.+defp is\(%Device/)).0
      return part.matches(of: /\[("[^\]]+)\]/).map { words in
        words.1.matches(of: /"(\w+)"/).map { String($0.1) }
      }
    }
  }

  func testTheAppKnowsAnActivityAndAnOff() throws {
    let tiles = try tiles
    XCTAssertEqual(Set(tiles), [["off"], ["activity"], ["off", "activity"]])
    let known = tiles.map {
      Key(house: "", path: "", name: "", room: "", roomPath: "", types: $0)
    }
    XCTAssertEqual(known.map(\.isOff), tiles.map { $0.contains("off") })
    XCTAssertEqual(known.map(\.isActivity), tiles.map { $0.contains("activity") })
  }

  func testEachPictureOfAKeyIsForATypeThatOracHas() throws {
    let files = Self.repo.appending(path: "priv/types").path()
    let types = try FileManager.default.contentsOfDirectory(atPath: files)
      .map { String($0.prefix { $0 != "." }) }
    XCTAssertEqual(Set(Key.pictures.keys).subtracting(try tiles.joined() + types), [])
  }

  @MainActor func testAPushWaitsForItsPageAsLongAsThePageWaitsForOrac() throws {
    let page = try text("assets/js/hands.js")
    let time = try XCTUnwrap(page.firstMatch(of: /const ASK_WAITS = ([\d_]+)/)).1
    let waits = Double(time.replacing("_", with: ""))
    XCTAssertEqual(waits, Questions.patience / .milliseconds(1))
  }

  /// Else a person would hear that nobody answers, while Orac still thinks.
  func testTheAppWaitsLongerForASentenceThanOracNeeds() throws {
    let orac = try text("lib/orac_web/controllers/app_controller.ex")
    let time = try XCTUnwrap(orac.firstMatch(of: /@answers_within :timer\.seconds\((\d+)\)/)).1
    XCTAssertGreaterThan(Door.thought, try XCTUnwrap(Double(time)))
  }

  func testTheAppSaysWhatOracSaysWhenItHasNoAnswer() throws {
    let words = "\"\(Siri.Trouble.noAnswer.words)\""
    XCTAssertTrue(try text("lib/orac/chat/words.ex").contains(words), words)
  }

  @MainActor func testOracSeesThatTheAppHasAPageForACamera() throws {
    let orac = try text("lib/orac_web/app_cameras.ex")
    let form = try XCTUnwrap(orac.firstMatch(of: /Regex\.run\(~r\/(.+)\/, browser\)/)).1
    let name = "Mobile/15E148 " + Pages.nameWithCameras
    let words = try XCTUnwrap(name.firstMatch(of: Regex(String(form)))?[1].substring)
    XCTAssertTrue(orac.contains("\"\(words)\" in String.split("), String(words))
  }

  func testTheAppAsksAtEachPortThatOracTakes() throws {
    let (first, last) = (Address.ports.lowerBound, Address.ports.upperBound)
    let settings = try text("config/runtime.exs")
    XCTAssertTrue(settings.contains("numbers: \(first)..\(last)"))
    // A person types no port when Orac has this one.
    XCTAssertTrue(settings.contains("do: \"\(first)\""))
  }

  func testTheAppAndOracTakeTheSameAddressesForThoseOfAHome() throws {
    let tests = try text("test/orac_web/at_home_test.exs")
    let lists = tests.matches(of: /(?s)@(at_home|foreign) ~w\((.+?)\)/)
    XCTAssertEqual(lists.map(\.1), ["at_home", "foreign"])
    for list in lists {
      for host in list.2.split(whereSeparator: \.isWhitespace) {
        let address = try XCTUnwrap(Address(typed: String(host)), String(host))
        XCTAssertEqual(address.isAtHome, list.1 == "at_home", String(host))
      }
    }
  }

  /// What the tests of Orac read too.
  private func examples<Examples: Decodable>() throws -> Examples {
    try JSONDecoder().decode(Examples.self, from: Data(text("test/support/trust.json").utf8))
  }

  func testTheAppTakesTheLinkOfOracApart() throws {
    struct Examples: Decodable {
      struct Link: Decodable {
        let house: String
        let at: String?
        let code: String
        let link: String
      }
      let links: [Link]
    }
    let examples: Examples = try examples()
    XCTAssertEqual(examples.links.map { $0.at == nil }, [false, true])
    for example in examples.links {
      let link = try XCTUnwrap(TrustLink(try XCTUnwrap(URL(string: example.link))))
      XCTAssertEqual(link.house, example.house)
      XCTAssertEqual(link.address, example.at.flatMap { Address(typed: $0) })
      XCTAssertEqual(link.code, example.code)
    }
  }

  func testAPhoneAndOracPutTheSameWordsTogether() throws {
    struct Examples: Decodable {
      struct Trust: Decodable {
        let house: String
        let code: String
        let key: String
        let was: String?
        let proof: String
        let words: String
      }
      let trusts: [Trust]
    }
    let examples: Examples = try examples()
    let trusts = examples.trusts
    XCTAssertEqual(trusts.map { $0.was == nil }, [true, false])
    for trust in trusts {
      let open = try XCTUnwrap(Data(base64Encoded: trust.key))
      // This key gives back what it has to sign.
      let key = PhoneKey(open: open, sealed: Data()) { $0 }
      let request = try TrustRequest(
        house: trust.house, code: trust.code, was: trust.was, key: key)
      XCTAssertEqual(request.key, trust.key)
      XCTAssertEqual(request.proof, trust.proof)
      XCTAssertEqual(request.signature, Data(trust.words.utf8).base64EncodedString())
    }
  }

  func testAnOrderHasTheSameWordsToo() throws {
    struct Examples: Decodable {
      struct Signed: Decodable {
        let house: String
        let with: String?
        let words: String
      }
      let orders: [Signed]
    }
    struct Orders: Decodable { let orders: [Order] }
    let (orders, examples): (Orders, Examples) = (try examples(), try examples())
    XCTAssertEqual(examples.orders.map { $0.with == nil }, [true, false])
    let key = PhoneKey(open: Data(), sealed: Data()) { $0 }
    for (order, example) in zip(orders.orders, examples.orders) {
      let signed = try SignedOrder(order, in: example.house, with: example.with, key: key)
      XCTAssertEqual(signed.number, order.number)
      XCTAssertEqual(signed.signature, Data(example.words.utf8).base64EncodedString())
    }
  }

  /// The page of a camera is the app's own, and it looks as those of the house do.
  func testTheAppHasTheSizesOfThePages() throws {
    let css = try text("assets/css/app.css").filter { !$0.isWhitespace }
    let number = #"([\d.]+)"#
    let narrow = try numbers(
      in: css,
      #"html\{[^}]*font-size:clamp\(\#(number)px,min\(100vw/\#(number),"#
        + #"100dvh/\#(number)\),\#(number)px\);"#)
    let wide = try numbers(
      in: css,
      #"@media\(width>=\#(number)px\)\{html\{font-size:clamp\(\#(number)px,"#
        + #"min\(100vw/\#(number),100dvh/\#(number),\(100dvh-var\(--inset-bottom\)\)/"#
        + #"\#(number)\),\#(number)px\);"#)

    let (from, bar) = (wide[0], CGFloat(20))
    func rem(_ width: CGFloat, _ height: CGFloat, bar: CGFloat = 0) -> CGFloat {
      let edges = EdgeInsets(top: 0, leading: 0, bottom: bar, trailing: 0)
      return CameraPlan(CGSize(width: width, height: height), edges: edges).rem
    }
    func same(_ rem: CGFloat, _ css: CGFloat) { XCTAssertEqual(rem, css, accuracy: 0.001) }
    // One size of the window for each number of the two rules.
    same(rem(100, 5000), narrow[0])
    same(rem(16 * narrow[1], 5000), 16)
    same(rem(from - 1, 16 * narrow[2]), 16)
    same(rem(from - 1, 5000), narrow[3])
    same(rem(from, 100), wide[1])
    same(rem(16 * wide[2], 5000), 16)
    same(rem(5000, 11 * wide[3]), 11)
    same(rem(5000, 16 * wide[4] + bar, bar: bar), 16)
    same(rem(5000, 5000), wide[5])
  }

  func testThePageOfACameraIsLikeThatOfADevice() throws {
    let pages = try text("lib/orac_web/components/screens.ex")
    XCTAssertTrue(pages.contains(#", \#(LikeThePages.wayBack)"}"#))
  }

  private func numbers(in text: String, _ pattern: String) throws -> [CGFloat] {
    let found = try XCTUnwrap(text.firstMatch(of: Regex(pattern)), pattern)
    return try found.output.dropFirst().map {
      CGFloat(try XCTUnwrap(Double(try XCTUnwrap($0.substring))))
    }
  }

  func testTheAppHasTheSignsOfThePages() throws {
    let parts = try text("lib/orac_web/components/parts.ex").split(separator: /\s+/).joined()
    for name in ["back", "camera"] {
      let folder = "native/apple/Orac/App/Signs.xcassets/\(name.capitalized).imageset"
      let sign = try text("\(folder)/\(name).svg")
      let shapes = try XCTUnwrap(sign.firstMatch(of: /<svg[^>]*>(.+)<\/svg>/)).1
      let same = #""\#(name)" => {24, ~s|\#(shapes)|}"#.split(separator: " ").joined()
      XCTAssertTrue(parts.contains(same), name)
    }
  }

  func testTheAppHasTheColoursOfThePages() throws {
    let css = try text("assets/css/app.css")
    let colours = [
      "ink": NSColor.ink, "paper": .paper, "brick": .brick, "edge": .edge, "quiet": .quiet,
      "yellow": .lit, "activity": .activity,
    ]
    for (name, colour) in colours {
      let parts = try XCTUnwrap(colour.usingColorSpace(.sRGB))
      let hex = hex([parts.redComponent, parts.greenComponent, parts.blueComponent])
      XCTAssertTrue(css.contains("--color-\(name): #\(hex);"), "\(name) is #\(hex) here")
    }
  }

  private func hex(_ parts: [CGFloat]) -> String {
    parts.map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined()
  }

  func testTheIconOfTheAppHasTheGroundOfTheIconOfThePages() throws {
    struct Icon: Decodable {
      struct Fill: Decodable { let solid: String }
      let fill: Fill
    }
    let file = try Data(text("native/apple/Orac/App/AppIcon.icon/icon.json").utf8)
    let fill = try JSONDecoder().decode(Icon.self, from: file).fill.solid
    // For example "srgb:1.00000,1.00000,1.00000,1.00000". The last one is how much covers.
    let parts = fill.split(separator: /[:,]/).compactMap { Double($0).map { CGFloat($0) } }
    let ground = ##"<rect width="36" height="36" fill="#\##(hex(parts.dropLast()))"/>"##
    XCTAssertTrue(try text("priv/static/images/icon.svg").contains(ground), ground)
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
    XCTAssertEqual(NSFont(name: Font.titles, size: 28)?.familyName, "Space Grotesk Light")
    XCTAssertEqual(NSFont(name: Font.lines, size: 18)?.familyName, "Inter")
  }
}
