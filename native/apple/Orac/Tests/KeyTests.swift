import AppIntents
import XCTest

@testable import Orac

/// The keys outside the pages, with made-up Oracs.
final class KeyTests: MadeUpHouseTests {
  private let questions = Questions()

  private func names(_ rooms: [Key.Room]) -> [String: [String]] {
    Dictionary(uniqueKeysWithValues: rooms.map { ($0.name, $0.keys.map(\.key.name)) })
  }

  // MARK: What a person chooses from

  func testAPersonChoosesFromTheKeysOfEachRoom() async throws {
    try await opened("home")
    let rooms = await ring.rooms()
    XCTAssertEqual(rooms.map(\.name), ["Kitchen", "The Den"])
    XCTAssertEqual(rooms.last?.keys.map(\.key.name), ["Watch TV", "Off", "Lamp"])
  }

  func testAPersonFindsAKeyByItsNameAndByItsRoom() async throws {
    try await opened("home")
    let lights = await ring.rooms(with: "ligh")
    XCTAssertEqual(names(lights), ["Kitchen": ["Lights"]])
    let kitchen = await ring.rooms(with: "kitch")
    XCTAssertEqual(names(kitchen), ["Kitchen": ["Lights", "Freezer"]])
    let nothing = await ring.rooms(with: "cellar")
    XCTAssertEqual(nothing, [])
  }

  func testWithTwoHousesEachRoomSaysItsHouse() async throws {
    try await opened("home", rooms: "[\(Self.kitchen)]")
    try await opened("beach", name: "Beach House", rooms: "[\(Self.kitchen)]")
    let rooms = await ring.rooms()
    XCTAssertEqual(rooms.map(\.name), ["Kitchen, Beach House", "Kitchen, Home"])
  }

  func testAnOracThatIsOlderThanTheKeysHasNone() async throws {
    let orac = try await opened("home")
    orac.answer("/app/house", .json(#"{"id": "home", "name": "Home"}"#))
    let rooms = await ring.rooms()
    XCTAssertEqual(rooms, [])
  }

  /// The Home Screen has keys before the person chooses some.
  func testTheFirstKeysAreThoseOfARoomWithAnActivity() async throws {
    try await opened("home")
    let keys = await ring.usual(2)
    XCTAssertEqual(keys.map(\.name), ["Watch TV", "Off"])
  }

  func testWithNoActivityTheFirstKeysAreThoseOfTheFirstRoom() async throws {
    try await opened("home", rooms: "[\(Self.kitchen)]")
    let keys = await ring.usual(4)
    XCTAssertEqual(keys.map(\.name), ["Lights", "Freezer"])
  }

  /// The Orac of the house that the person has opened last is older than the keys.
  func testTheFirstKeysAreNeverThoseOfAnotherHouse() async throws {
    try await opened("home")
    _ = await ring.rooms()
    let office = try await opened("office")
    office.answer("/app/house", .json(#"{"id": "office", "name": "Office"}"#))
    let keys = await ring.usual(4)
    XCTAssertEqual(keys, [])
  }

  func testWithNoHouseThereAreNoKeys() async {
    let keys = await ring.usual(4)
    XCTAssertEqual(keys, [])
  }

  // MARK: What the app remembers

  func testFarFromHomeAKeyIsStillThere() async throws {
    let orac = try await opened("home")
    let lights = try await key("Lights")
    orac.stop()
    XCTAssertEqual(ring.known([lights.id, "home/home/cellar/lamp"]), [lights])
    let rooms = await ring.rooms()
    let all = ["Kitchen": ["Lights", "Freezer"], "The Den": ["Watch TV", "Off", "Lamp"]]
    XCTAssertEqual(names(rooms), all)
  }

  func testAKeyHasTheNameThatItHasNow() async throws {
    let orac = try await opened("home")
    let lights = try await key("Lights")
    let renamed = Self.kitchen.replacing("Lights", with: "Ceiling")
    orac.answer("/app/house", .house("home", rooms: "[\(renamed)]"))
    _ = await ring.rooms()
    XCTAssertEqual(ring.known([lights.id]).map(\.name), ["Ceiling"])
  }

  /// Else a key would lose its setting when a file has a mistake for a moment.
  func testTheAppStillKnowsAKeyThatTheHouseHasNoMore() async throws {
    let orac = try await opened("home")
    let lights = try await key("Lights")
    orac.answer("/app/house", .house("home"))
    let rooms = await ring.rooms()
    XCTAssertEqual(rooms, [])
    XCTAssertEqual(ring.known([lights.id]), [lights])
    let now = await ring.now(lights)
    XCTAssertEqual(now.state, .noAnswer)
  }

  func testTheKeysOfAHouseThatAPersonForgetsAreGone() async throws {
    try await opened("home")
    let lights = try await key("Lights")
    let home = try XCTUnwrap(houses.all.first)
    houses.forget(home)
    houses.opened(home)
    XCTAssertEqual(ring.known([lights.id]), [])
  }

  /// Also not the last pushes, and the room of the menu bar.
  func testTheAppKeepsNothingOfAHouseThatAPersonForgets() async throws {
    let id = "house-by-the-sea"
    let orac = try await opened(id)
    let lights = try await key("Lights")
    _ = try await panel(of: "Kitchen")
    Pushes(memory: memory).keep(lights, .on)
    orac.stop()
    _ = await ring.now(lights)
    XCTAssertEqual(kept(of: id), ["houses", "keys.\(id)", "menu bar", "pushes", "silence.\(id)"])
    houses.forget(try XCTUnwrap(houses.all.first))
    XCTAssertEqual(kept(of: id), [])
  }

  /// The names of all that the app has kept of this house.
  private func kept(of house: House.ID) -> [String] {
    memory.dictionaryRepresentation().filter { name, thing in
      let words = (thing as? Data).map { String(decoding: $0, as: UTF8.self) } ?? ""
      return (name + words).contains(house)
    }.keys.sorted()
  }

  func testAForgottenHouseTakesNothingOfAnotherOne() async throws {
    try await opened("home")
    let lights = try await key("Lights")
    _ = try await panel(of: "Kitchen")
    Pushes(memory: memory).keep(lights, .on)
    try await opened("beach")
    _ = await ring.rooms()
    houses.forget(try XCTUnwrap(houses.all.first { $0.id == "beach" }))
    XCTAssertEqual(ring.known([lights.id]), [lights])
    XCTAssertEqual(ring.chosen, .init(house: "home", path: "home/kitchen"))
    XCTAssertEqual(Pushes(memory: memory).at(.now).mapValues(\.state), [lights.id: .on])
  }

  // MARK: What a key shows

  func testAKeyShowsWhatIsOnNow() async throws {
    try await opened("home")
    var lit: [String: Bool] = [:]
    for name in ["Lights", "Freezer", "Watch TV", "Off", "Lamp"] {
      lit[name] = await ring.now(try await key(name)).isLit
    }
    let isOn = ["Lights": true, "Freezer": false, "Watch TV": true, "Off": false, "Lamp": false]
    XCTAssertEqual(lit, isOn)
  }

  /// On the network of a second house, its Orac can have the same address.
  func testAKeyShowsNothingOfAnotherHouse() async throws {
    let orac = try await opened("home")
    let lights = try await key("Lights")
    orac.answer("/app/house", .house("beach", rooms: "[\(Self.kitchen)]"))
    let now = await ring.now(lights)
    XCTAssertEqual(now.state, .noAnswer)
  }

  func testAnotherHouseAtTheAddressHearsNothingOfAPush() async throws {
    let orac = try await opened("home")
    let lights = try await key("Lights")
    orac.answer("/app/house", .house("beach"))
    orac.answer("/app/push", said("on"))
    let answer = await ring.push(lights, nil)
    XCTAssertEqual(answer, .done(.noAnswer))
    let pushes = try orac.pushes
    XCTAssertEqual(pushes, [])
  }

  func testFarFromHomeThePushedKeySaysThatTheHouseDoesNotAnswer() async throws {
    let orac = try await opened("home")
    let (lights, lamp) = (try await key("Lights"), try await key("Lamp"))
    orac.stop()
    let answer = await ring.push(lights, nil)
    XCTAssertEqual(answer, .done(.noAnswer))
    Pushes(memory: memory).keep(lights, .noAnswer)
    let (pushed, other) = (await ring.now(lights), await ring.now(lamp))
    XCTAssertEqual(pushed.trouble?.words, "Not answering")
    XCTAssertEqual(pushed.trouble?.picture, "wifi.slash")
    XCTAssertFalse(pushed.isLit)
    XCTAssertNil(other.trouble)
    XCTAssertFalse(other.isLit)
  }

  /// The system asks for one key after the other, and a phone that is far from
  /// home waits for each answer.
  func testAfterOneSilentAnswerTheOtherKeysDoNotWait() async throws {
    let orac = try await opened("home")
    let (lights, lamp) = (try await key("Lights"), try await key("Lamp"))
    orac.answer("/app/house", .status(500))
    _ = await ring.now(lights)
    let asked = orac.asked
    _ = await ring.now(lamp)
    XCTAssertEqual(orac.asked, asked)
  }

  func testAfterAPushThatNobodyAnswersTheOtherKeysDoNotWait() async throws {
    let orac = try await opened("home")
    let (lights, lamp) = (try await key("Lights"), try await key("Lamp"))
    orac.answer("/app/house", .status(500))
    _ = await ring.push(lights, nil)
    let asked = orac.asked
    _ = await ring.now(lamp)
    XCTAssertEqual(orac.asked, asked)
  }

  func testAPushEndsTheSilence() async throws {
    let orac = try await opened("home")
    let lights = try await key("Lights")
    orac.answer("/app/house", .status(500))
    _ = await ring.now(lights)
    orac.answer("/app/house", .house("home", rooms: "[\(Self.kitchen)]"))
    orac.answer("/app/push", said("on"))
    _ = await ring.push(lights, nil)
    let now = await ring.now(lights)
    XCTAssertEqual(now.state, .on)
  }

  /// Eg when a person closes the panel of the menu bar before the answer is there.
  func testAQuestionThatSomebodyStopsMakesNoSilence() async throws {
    let orac = try await opened("home")
    let lights = try await key("Lights")
    orac.answer("/app/house", .nothing)
    let asked = orac.asked
    let look = Task { await ring.now(lights) }
    try await until("the house has the question") { orac.asked != asked }
    look.cancel()
    _ = await look.value
    orac.answer("/app/house", .house("home", rooms: "[\(Self.kitchen)]"))
    let now = await ring.now(lights)
    XCTAssertEqual(now.state, .on)
  }

  /// A type that a person has made has no picture of its own.
  func testAKeyHasThePictureOfWhatItIs() async throws {
    try await opened("home")
    let names = [
      "Lights": "lightbulb.fill", "Freezer": "powerplug.fill", "Watch TV": "play.fill",
      "Off": "power", "Lamp": "lightbulb.fill",
    ]
    for (name, picture) in names {
      let key = try await key(name)
      XCTAssertEqual(key.picture, picture, name)
      XCTAssertNotNil(NSImage(systemSymbolName: picture, accessibilityDescription: nil), picture)
    }
  }

  /// Eg "Good Night". It has the picture of an Off, and as little to turn off.
  func testAnActivityThatOnlyTurnsThingsOffShowsAsAnOff() async throws {
    let night = """
      {"id": "home/den/good-night", "name": "Good Night", "is": ["off", "activity"], "state": "on"}
      """
    try await opened(
      "home", rooms: #"[{"id": "home/den", "name": "The Den", "keys": [\#(night)]}]"#)
    let key = try await key("Good Night")
    let isLit = await ring.now(key).isLit
    XCTAssertFalse(isLit)
    XCTAssertEqual(key.picture, "power")
    XCTAssertNil(key.turn(from: true))
  }

  // MARK: A push

  private func said(_ state: String, _ more: String = "") -> MadeUpOrac.Answer {
    .json(#"{"id": "x", "name": "x", "is": [], "state": "\#(state)"\#(more)}"#)
  }

  func testAKeyThatShowsOnNeverTurnsItsThingOn() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", said("off"))
    let lights = try await key("Lights")
    let answer = await ring.push(lights, lights.turn(from: true))
    XCTAssertEqual(answer, .done(.off))
    let push = ["house": "home", "id": "home/kitchen/lights", "turn": "off", "by": "hand"]
    XCTAssertEqual(try orac.pushes, [push])
  }

  func testAKeyThatShowsOffDoesWhatTheTileDoes() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", said("on"))
    let lights = try await key("Lights")
    let answer = await ring.push(lights, lights.turn(from: false))
    XCTAssertEqual(answer, .done(.on))
    XCTAssertEqual(try orac.pushes, [["house": "home", "id": "home/kitchen/lights", "by": "hand"]])
  }

  func testAnActivityAndAnOffHaveNoOnAndOff() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", said("changing"))
    for name in ["Watch TV", "Off"] {
      let key = try await key(name)
      let answer = await ring.push(key, key.turn(from: true))
      XCTAssertEqual(answer, .done(.changing))
    }
    let pushes = ["home/den/watch-tv", "home/den/off"].map {
      ["house": "home", "id": $0, "by": "hand"]
    }
    XCTAssertEqual(try orac.pushes, pushes)
  }

  func testAPushCanNeedAYesFirst() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", said("on", #", "asks": true"#))
    let answer = await ring.push(try await key("Freezer"), .off)
    XCTAssertEqual(answer, .asks)
  }

  /// Orac takes no push for another house, and a key that is gone does nothing.
  func testAPushThatOracDoesNotTakeSaysSo() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", .status(404))
    let answer = await ring.push(try await key("Lights"), nil)
    XCTAssertEqual(answer, .done(.noAnswer))
  }

  /// The system has not brought the app to the front, eg because the person did not
  /// unlock the phone.
  func testAQuestionGoesWhenTheAppDoesNotComeToTheFront() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", said("on", #", "asks": true"#))
    let freezer = try await key("Freezer")
    try await ring.push(freezer, .off, askingWith: questions) {
      XCTAssertEqual(questions.waiting?.key, freezer)
      XCTAssertEqual(questions.waiting?.turn, .off)
    }
    XCTAssertNotNil(questions.waiting)
    do {
      try await ring.push(freezer, .off, askingWith: questions) { throw CancellationError() }
      XCTFail("Nobody hears that the app has not come")
    } catch is CancellationError {}
    XCTAssertNil(questions.waiting)
    XCTAssertEqual(Pushes(memory: memory).at(.now), [:])
  }

  /// Eg the file of a lamp is gone. The system asks for all keys after the push, and the
  /// house is still there.
  func testAfterANoOfOracTheOtherKeysShowWhatIsOn() async throws {
    let orac = try await opened("home")
    let (lamp, lights) = (try await key("Lamp"), try await key("Lights"))
    for no in [404, 400] {
      orac.answer("/app/push", .status(no))
      _ = await ring.push(lamp, nil)
      let now = await ring.now(lights)
      XCTAssertEqual(now.state, .on, "\(no)")
    }
  }

  // MARK: The Home Screen

  func testAPushOnTheHomeScreenNeedsNoAppInFront() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", said("off"))
    let lights = try await key("Lights")
    try await ring.push(lights, nil, askingWith: questions) { XCTFail("The app came to the front") }
    XCTAssertNil(questions.waiting)
    XCTAssertEqual(Pushes(memory: memory).at(.now).mapValues(\.state), [lights.id: .off])
  }

  func testAKeyOfTheHomeScreenSaysForAWhileWhatAPushHasDone() async throws {
    try await opened("home")
    let (lights, off) = (try await key("Lights"), try await key("Off"))
    let words: [(Key, Key.State?, String?)] = [
      (lights, .on, "On"), (lights, .off, "Off"), (lights, .changing, "One moment"),
      (lights, .failed, "Did not work"), (lights, .noAnswer, "Not answering"), (lights, nil, nil),
      (off, .on, nil), (off, .changing, "One moment"), (off, .noAnswer, "Not answering"),
    ]
    for (key, state, word) in words {
      XCTAssertEqual(Key.Now(key: key, state: state, isAnswer: true).outcome, word)
    }
  }

  func testAPushCountsForAMinuteAndAnActivityForLess() async throws {
    try await opened("home")
    let (lights, watch) = (try await key("Lights"), try await key("Watch TV"))
    let pushes = Pushes(memory: memory)
    let now = Date.now
    pushes.keep(lights, .on, at: now)
    pushes.keep(watch, .changing, at: now)
    XCTAssertEqual(pushes.at(now + 9).mapValues(\.state), [lights.id: .on, watch.id: .changing])
    XCTAssertEqual(pushes.at(now + 59).mapValues(\.state), [lights.id: .on])
    XCTAssertEqual(pushes.at(now + 61), [:])
  }

  func testAKeyOfTheHomeScreenIsOnlyANameAgainAfterItsOwnTime() async throws {
    try await opened("home")
    let keys = [try await key("Lights"), try await key("Watch TV")]
    let (pushes, now) = (Pushes(memory: memory), Date.now)
    pushes.keep(keys[0], .on, at: now)
    pushes.keep(keys[1], .changing, at: now)
    let times = pushes.timeline(of: keys, from: now)
    XCTAssertEqual(times.map(\.date), [now, now + 10, now + 60])
    XCTAssertEqual(
      times.map { $0.keys.map(\.outcome) }, [["On", "One moment"], ["On", nil], [nil, nil]])
    XCTAssertEqual(pushes.timeline(of: keys, from: now + 60).map(\.date), [now + 60])
  }

  // MARK: The menu bar of a Mac

  /// The panel with the keys of this room. It asks the house again only when a
  /// test says so.
  private func panel(of name: String) async throws -> RoomKeys {
    let rooms = await ring.rooms()
    let panel = panel()
    await panel.choose(try XCTUnwrap(rooms.first { $0.name == name }))
    return panel
  }

  private func panel() -> RoomKeys {
    let patience = RoomKeys.Patience(
      betweenLooks: .milliseconds(20), beforeDown: .milliseconds(200))
    return RoomKeys(memory: memory, questions: questions, patience: patience)
  }

  /// A person looks at the panel until the test ends.
  private func open(_ panel: RoomKeys) {
    let watching = Task { await panel.watch() }
    addTeardownBlock { watching.cancel() }
  }

  private func key(_ name: String, in panel: RoomKeys) throws -> Key.Now {
    try panel.now(XCTUnwrap(panel.room?.keys.first { $0.key.name == name }))
  }

  func testTheMenuBarHasTheKeysOfARoomWithAnActivity() async throws {
    try await opened("home")
    let panel = panel()
    open(panel)
    try await until("the room is there") { panel.room?.isRemembered == false }
    XCTAssertEqual(panel.room?.name, "The Den")
    XCTAssertEqual(panel.room?.keys.map(\.key.name), ["Watch TV", "Off", "Lamp"])
  }

  func testTheMenuBarKeepsTheRoomThatAPersonHasChosen() async throws {
    try await opened("home")
    _ = try await panel(of: "Kitchen")
    let later = panel()
    open(later)
    try await until("the room is there") { later.room?.isRemembered == false }
    XCTAssertEqual(later.room?.name, "Kitchen")
  }

  func testTheRoomStaysAlsoWithAnotherName() async throws {
    let orac = try await opened("home")
    let panel = try await panel(of: "Kitchen")
    let rooms = "[\(Self.den), \(Self.kitchen.replacing("Kitchen", with: "Cuisine"))]"
    orac.answer("/app/house", .house("home", rooms: rooms))
    open(panel)
    try await until("the room has its new name") { panel.room?.name == "Cuisine" }
  }

  /// In the second house, nobody has looked at the keys yet.
  func testThePanelHasTheRoomsOfEachHouse() async throws {
    try await opened("home", rooms: "[\(Self.kitchen)]")
    try await opened("beach", name: "Beach House", rooms: "[\(Self.den)]")
    let panel = panel()
    open(panel)
    try await until("all rooms are there") {
      panel.rooms.map(\.name) == ["The Den, Beach House", "Kitchen, Home"]
    }
  }

  func testAnOpenPanelShowsWhatHappensInTheHouse() async throws {
    let orac = try await opened("home")
    let panel = try await panel(of: "Kitchen")
    open(panel)
    XCTAssertEqual(try key("Lights", in: panel).state, .on)
    let off = Self.kitchen.replacing(#""state": "on""#, with: #""state": "off""#)
    orac.answer("/app/house", .house("home", rooms: "[\(off)]"))
    try await until("the lights are off") { try key("Lights", in: panel).state == .off }
  }

  func testAKeyOfThePanelSaysWhyItShowsNoSwitch() async throws {
    try await opened("home")
    let lights = try await key("Lights")
    let words: [(Key.State?, String?)] = [
      (.on, nil), (.off, nil), (nil, nil),
      (.changing, "One moment"), (.failed, "Did not work"), (.noAnswer, "Not answering"),
    ]
    for (state, word) in words {
      XCTAssertEqual(Key.Now(key: lights, state: state).inPlaceOfSwitch, word)
    }
  }

  func testAPushInThePanelShowsAtOnce() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", .nothing)
    let panel = try await panel(of: "The Den")
    let lamp = try key("Lamp", in: panel)
    XCTAssertFalse(lamp.isLit)
    let push = Task { await panel.push(lamp) }
    addTeardownBlock { push.cancel() }
    try await until("the lamp is on its way") { try key("Lamp", in: panel).state == .changing }
  }

  /// The house can still say for a moment how the thing was before.
  func testThePanelShowsWhatAPushHasDone() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", said("off"))
    let panel = try await panel(of: "Kitchen")
    let needsYes = await panel.push(try key("Lights", in: panel))
    XCTAssertFalse(needsYes)
    XCTAssertEqual(try key("Lights", in: panel).state, .off)
    let push = ["house": "home", "id": "home/kitchen/lights", "turn": "off", "by": "hand"]
    XCTAssertEqual(try orac.pushes, [push])
  }

  func testAfterAPushTheHouseSaysHowItGoesOn() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", said("on"))
    let panel = try await panel(of: "The Den")
    _ = await panel.push(try key("Lamp", in: panel))
    XCTAssertEqual(try key("Lamp", in: panel).state, .on)
    open(panel)
    let off = Self.den.replacing(#""state": null"#, with: #""state": "off""#)
    orac.answer("/app/house", .house("home", rooms: "[\(off)]"))
    try await until("the lamp is off") { try key("Lamp", in: panel).state == .off }
  }

  /// The first click turns the lamp on, and the second one must not turn it off.
  func testADoubleClickWantsTheSameTwice() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", .nothing)
    let panel = try await panel(of: "The Den")
    for _ in 1...2 {
      let lamp = try key("Lamp", in: panel)
      let push = Task { await panel.push(lamp) }
      addTeardownBlock { push.cancel() }
      try await until("the lamp is on its way") { try key("Lamp", in: panel).state == .changing }
    }
    try await until("both pushes are there") { try orac.pushes.count == 2 }
    XCTAssertEqual(try orac.pushes.compactMap { $0["turn"] }, [])
  }

  func testAPushInThePanelCanNeedAYesFirst() async throws {
    let orac = try await opened("home")
    orac.answer("/app/push", said("on", #", "asks": true"#))
    let panel = try await panel(of: "Kitchen")
    let needsYes = await panel.push(try key("Lights", in: panel))
    XCTAssertTrue(needsYes)
    XCTAssertEqual(questions.waiting?.key.name, "Lights")
    XCTAssertEqual(questions.waiting?.turn, .off)
    XCTAssertEqual(try key("Lights", in: panel).state, .on)
  }

  func testThePanelSaysThatTheHouseIsAwayAndComesBackWithIt() async throws {
    let orac = try await opened("home")
    let panel = try await panel(of: "Kitchen")
    orac.answer("/app/house", .status(500))
    open(panel)
    try await until("the panel is reconnecting") { panel.silence == .reconnecting }
    try await until("the connection is down") { panel.silence == .down }
    XCTAssertEqual(panel.room?.name, "Kitchen")
    orac.answer("/app/house", .house("home", rooms: "[\(Self.kitchen)]"))
    try await until("the keys are back") { panel.silence == nil }
    XCTAssertEqual(try key("Lights", in: panel).state, .on)
  }

  /// A person sees the panel, so it does not wait as the keys on a phone do.
  func testThePanelAsksASilentHouseAgainAtOnce() async throws {
    let orac = try await opened("home")
    let panel = try await panel(of: "Kitchen")
    orac.answer("/app/house", .status(500))
    _ = await ring.rooms()
    let asked = orac.asked
    await panel.choose(try XCTUnwrap(panel.room))
    XCTAssertEqual(orac.asked, asked + ["/app/house"])
  }

  /// The other house can be far away, and then each question to it takes a while.
  func testThePanelAsksOnlyTheHouseOfItsRoom() async throws {
    let beach = try await opened("beach", name: "Beach House")
    let home = try await opened("home")
    let panel = try await panel(of: "Kitchen, Beach House")
    let (before, asked) = (home.asked, beach.asked)
    await panel.choose(try XCTUnwrap(panel.room))
    XCTAssertEqual(home.asked, before)
    XCTAssertEqual(beach.asked, asked + ["/app/house"])
  }
}
