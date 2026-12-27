import XCTest

@testable import Orac

/// What a person asks of Siri, with a made-up Orac. No test speaks to Siri itself.
final class SiriTests: MadeUpHouseTests {
  private lazy var siri = Siri(ring: ring) {}

  // MARK: What Siri does

  private func said(_ words: String, _ more: String = "") -> MadeUpOrac.Answer {
    .json(#"{"id": "x", "name": "x", "is": [], "says": "\#(words)"\#(more)}"#)
  }

  /// With a question, Orac also says the state of the thing now.
  private func asks(_ question: String, state: String = "on") -> MadeUpOrac.Answer {
    said(question, #", "asks": true, "state": "\#(state)""#)
  }

  /// A push that ends in trouble, and never with a question.
  private func trouble(_ name: String, _ turn: Key.Turn?) async throws -> Siri.Trouble? {
    let key = try await key(name)
    do {
      _ = try await siri.push(key, turn) { XCTFail($0) }
      return nil
    } catch { return error as? Siri.Trouble }
  }

  func testAnActivityStartsAndSiriSaysWhatOracSays() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", said("Watch TV is starting in The Den."))
    let words = try await siri.push(try await key("Watch TV"), nil) { XCTFail($0) }
    XCTAssertEqual(words, "Watch TV is starting in The Den.")
    XCTAssertEqual(try orac.pushes, [["house": "home", "id": "home/den/watch-tv", "by": "siri"]])
  }

  func testATurnGoesWithThePush() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", said("Lamp on."))
    _ = try await siri.push(try await key("Lamp"), .on) { XCTFail($0) }
    let push = ["house": "home", "id": "home/den/lamp", "turn": "on", "by": "siri"]
    XCTAssertEqual(try orac.pushes, [push])
  }

  /// A shortcut that turns a thing off can have the id of an activity by now. Orac
  /// refuses its turn then, and without one the activity would start.
  func testAnOffKeepsItsTurnAlsoForAnActivity() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", .status(400))
    _ = try await trouble("Watch TV", .off)
    let push = ["house": "home", "id": "home/den/watch-tv", "turn": "off", "by": "siri"]
    XCTAssertEqual(try orac.pushes, [push])
  }

  func testBeforeARoomGoesOffSiriAsksInTheWordsOfOrac() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", asks("Turn off The Den?"))
    var questions: [String] = []
    let words = try await siri.push(try await key("Off"), .off) { question in
      questions.append(question)
      orac.answer("/app/push", said("The Den off."))
    }
    XCTAssertEqual(words, "The Den off.")
    XCTAssertEqual(questions, ["Turn off The Den?"])
    let push = ["house": "home", "id": "home/den/off", "by": "siri"]
    XCTAssertEqual(try orac.pushes, [push, push.merging(["yes": "Turn off The Den?"]) { $1 }])
  }

  /// A thing keeps the state of a push that failed until the next one.
  func testSiriAsksAlsoAfterAPushThatFailed() async throws {
    let orac = try await opened("home")
    for state in ["failed", "no_answer"] {
      orac.answer("/app/push", asks("Turn off The Den?", state: state))
      let words = try await siri.push(try await key("Off"), nil) { _ in
        orac.answer("/app/push", said("The Den off."))
      }
      XCTAssertEqual(words, "The Den off.")
    }
  }

  func testAfterANoNothingMoreGoesOut() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", asks("Turn off The Den?"))
    let off = try await key("Off")
    do {
      _ = try await siri.push(off, nil) { _ in throw CancellationError() }
      XCTFail("It went on after a no")
    } catch is CancellationError {}
    XCTAssertEqual(try orac.pushes, [["house": "home", "id": "home/den/off", "by": "siri"]])
  }

  /// Somebody has changed the files of the house while Siri asked.
  func testAYesCountsOnlyForItsOwnQuestion() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", asks("Turn off The Den?"))
    var next = [asks("Turn off The Study?"), said("The Study off.")]
    var questions: [String] = []
    _ = try await siri.push(try await key("Off"), nil) { question in
      questions.append(question)
      orac.answer("/app/push", next.removeFirst())
    }
    XCTAssertEqual(questions, ["Turn off The Den?", "Turn off The Study?"])
    XCTAssertEqual(try orac.pushes.map { $0["yes"] }, [nil] + questions)
  }

  func testAThingThatDoesNotAnswerIsTrouble() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", said("No answer from Lamp.", #", "state": "no_answer""#))
    let trouble = try await trouble("Lamp", .on)
    XCTAssertEqual(trouble, .init(words: "No answer from Lamp."))
  }

  func testAnotherHouseAtTheAddressHearsNothingOfAPush() async throws {
    let orac = try await opened("home")
    let lamp = try await key("Lamp")
    orac.answer("/app/house", .house("beach"))
    orac.answer("/app/push", said("Lamp on."))
    do {
      _ = try await siri.push(lamp, .on) { XCTFail($0) }
      XCTFail("Another house has answered")
    } catch { XCTAssertEqual(error as? Siri.Trouble, .init(words: "The connection is down.")) }
    XCTAssertEqual(try orac.pushes, [])
  }

  /// An Off that comes twice could end a film that somebody has started meanwhile.
  func testAHouseThatDoesNotAnswerGetsNoSecondPush() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", .status(500))
    let trouble = try await trouble("Lamp", .off)
    XCTAssertEqual(trouble, .init(words: "The connection is down."))
    let push = ["house": "home", "id": "home/den/lamp", "turn": "off", "by": "siri"]
    XCTAssertEqual(try orac.pushes, [push])
  }

  /// Else each key would say for a few seconds that nobody answers.
  func testAHouseIsNotSilentBecauseSomebodyStopsSiri() async throws {
    let orac = try await opened("home")
    let lights = try await key("Lights")
    orac.answer("/app/house", .lines([]))
    let action = Task { try await siri.push(lights, .off) { XCTFail($0) } }
    try await until("the app looks for the house") { orac.open == 1 }
    action.cancel()
    _ = await action.result
    orac.answer("/app/house", .house("home", rooms: "[\(Self.kitchen)]"))
    let now = await ring.now(lights)
    XCTAssertEqual(now.state, .on)
  }

  // MARK: The names

  private func made(_ name: String, in room: String, _ types: String...) -> Key {
    let place = "home/\(room.lowercased())"
    return Key(
      house: "home", path: "\(place)/\(name.lowercased())", name: name, room: room,
      roomPath: place, types: types)
  }

  private func words(_ kind: Name.Kind, _ keys: Key...) -> [String] {
    Name.all(kind, of: keys).map(\.words)
  }

  func testEachKindOfNameHasItsKeys() {
    let (watch, off) = (made("Watch TV", in: "Den", "activity"), made("Off", in: "Den", "off"))
    let lamp = made("Lamp", in: "Den", "light")
    XCTAssertEqual(words(.activities, watch, off, lamp), ["Watch TV"])
    XCTAssertEqual(words(.things, watch, off, lamp), ["Lamp"])
    XCTAssertEqual(words(.offs, watch, off, lamp), ["Den", "Lamp"])
  }

  /// It only turns things off, and still it is not the Off of its room.
  func testGoodNightIsAnActivity() {
    let night = made("Good Night", in: "Den", "off", "activity")
    let off = made("Off", in: "Den", "off")
    XCTAssertEqual(words(.activities, night, off), ["Good Night"])
    XCTAssertEqual(words(.offs, night, off), ["Den"])
  }

  func testANameInTwoRoomsIsOneNameAndEachRoomHasItsOwnToo() throws {
    let keys = ["Den", "Attic"].map { made("Lights", in: $0, "group", "light") }
    let names = Name.all(.things, of: keys)
    XCTAssertEqual(names.map(\.words), ["Lights", "Den Lights", "Attic Lights"])
    XCTAssertEqual(names.map(\.keys), [keys, [keys[0]], [keys[1]]])
    XCTAssertTrue(names[0].isOneInARoom)
    XCTAssertEqual(names[0].choices.map(\.words), ["Den", "Attic"])
  }

  /// "Turn off Den" can mean the lights with that name, or everything there.
  func testAThingWithTheNameOfItsRoomIsNotTheWholeRoom() throws {
    let keys = [made("Off", in: "Den", "off"), made("Den", in: "Den", "group", "light")]
    let names = Name.all(.offs, of: keys)
    XCTAssertEqual(names.map(\.words), ["Den", "Everything in Den"])
    XCTAssertFalse(names[0].isOneInARoom)
    XCTAssertEqual(names[0].choices.map(\.words), ["Everything in Den", "Den"])
  }

  func testANameHasOtherWordsWithItsRoom() {
    let others = [
      made("Lamp", in: "Den", "light"): ["Den Lamp", "Lamp in Den", "Lamp in the Den"],
      made("Lamp", in: "The Den", "light"): ["The Den Lamp", "Lamp in The Den"],
      made("Den Lamp", in: "Den", "light"): ["Den Lamp in Den", "Den Lamp in the Den"],
      made("Off", in: "Den", "off"): ["Everything in Den", "Everything in the Den"],
    ]
    for (key, words) in others {
      XCTAssertEqual(Name.all(.offs, of: [key]).map(\.also), [words], key.name)
    }
  }

  /// Siri takes only so many. A whole room counts most, and then a group. And no name
  /// gets second words before each one has its best.
  func testWithTooManyWordsTheFirstOnesStay() {
    let keys = [
      made("Lamp", in: "Den", "light"), made("Lights", in: "Den", "group", "light"),
      made("Off", in: "Den", "off"),
    ]
    XCTAssertEqual(Name.all(.offs, of: keys, most: 2).map(\.words), ["Den", "Lights"])
    let names = Name.all(.offs, of: keys, most: 4)
    XCTAssertEqual(names.map(\.words), ["Den", "Lights", "Lamp"])
    XCTAssertEqual(names.map(\.also), [["Everything in Den"], [], []])
    XCTAssertEqual(
      Name.all(.offs, of: keys, most: 6).map(\.also),
      [["Everything in Den"], ["Den Lights"], ["Den Lamp"]])
  }

  /// The build puts the phrases into a file in the app, and Siri has them from there.
  func testAllPhrasesWithAllNamesAreNoMoreThanSiriTakes() throws {
    struct App: Decodable {
      struct Shortcut: Decodable {
        struct Phrase: Decodable { let key: String }
        let phraseTemplates: [Phrase]
      }
      let autoShortcuts: [Shortcut]
    }
    let file = try XCTUnwrap(
      Bundle.main.url(
        forResource: "extract", withExtension: "actionsdata", subdirectory: "Metadata.appintents"))
    let app = try JSONDecoder().decode(App.self, from: Data(contentsOf: file))
    let phrases = app.autoShortcuts.flatMap(\.phraseTemplates).map(\.key)
    XCTAssertTrue(phrases.contains("${activity} with ${applicationName}"))
    let others = Bundle.main.object(forInfoDictionaryKey: "INAlternativeAppNames") as? [Any]
    let namesOfTheApp = 1 + (try XCTUnwrap(others).count)
    XCTAssertLessThanOrEqual(phrases.count * namesOfTheApp * Phrases.mostNames, 1000)
  }

  func testSiriGetsTheNamesAtTheStartAndAgainWhenTheyChange() async throws {
    let orac = try await opened("home")
    var told: [[String]] = []
    let siri = Siri(ring: ring) { [ring] in
      told.append(ring.names(.things, with: ["home/home/den/lamp"]).map(\.words))
    }
    await siri.learn()
    XCTAssertEqual(orac.asked, ["/app/house"])
    await siri.learn()
    XCTAssertEqual(told, [["Lamp"]])
    let renamed = Self.den.replacing(#""name": "Lamp""#, with: #""name": "Lantern""#)
    orac.answer("/app/house", .house("home", rooms: "[\(renamed)]"))
    await siri.learn()
    XCTAssertEqual(told, [["Lamp"], ["Lantern"]])
  }

  // MARK: A shortcut that a person has made

  func testAShortcutHasItsNamesAlsoFarFromHome() async throws {
    let orac = try await opened("home")
    let names = await ring.names(.offs)
    XCTAssertEqual(names.map(\.words), ["The Den", "Lights", "Freezer", "Lamp"])
    orac.stop()
    XCTAssertEqual(ring.names(.offs, with: names.map(\.id)), names)
  }

  func testAShortcutMeansAllItsKeysAlsoWhenOneGetsAnotherName() async throws {
    let same = Self.den.replacing("Lamp", with: "Lights")
    let orac = try await opened("home", rooms: "[\(Self.kitchen), \(same)]")
    let names = await ring.names(.things)
    let lights = try XCTUnwrap(names.first)
    XCTAssertEqual(lights.keys.map(\.room), ["Kitchen", "The Den"])
    let rooms = "[\(Self.kitchen), \(Self.den)]"
    orac.answer("/app/house", .house("home", rooms: rooms))
    _ = await ring.rooms()
    let now = ring.names(.things, with: [lights.id])
    XCTAssertEqual(now.map(\.words), ["Lights"])
    XCTAssertEqual(now.map { $0.keys.map(\.name) }, [["Lights", "Lamp"]])
  }
}
