import AppIntents

/// What a person asks of Siri, eg "Watch TV with Orac". Orac is an assistant then,
/// as in the chat: it asks before it turns a room off, and it says what has become
/// of the push. The rule and the words for that are in Orac (`OracWeb.Siri`), and
/// the app has none.
@MainActor
final class Siri {
  /// The thing did not do it, or nobody can reach the house.
  struct Trouble: Error, Equatable, CustomLocalizedStringResourceConvertible {
    let words: String
    var localizedStringResource: LocalizedStringResource { "\(words)" }

    /// The app asks that where a person can read all that goes to Claude (`TalkView`).
    static let notAllowed = Self(
      words: "First open Orac, and talk to it once. It asks if your words may go to Claude.")
    static let noHouse = Self(words: "Open Orac at home first.")
    /// Orac says the same when it does not know why (`Orac.Chat.Words`).
    static let noAnswer = Self(words: "Orac could not answer that.")
  }

  static let shared = Siri()

  private let ring: Keyring
  private let memory: UserDefaults
  private let tell: () -> Void
  private var names: [[Name]]?

  init(
    ring: Keyring = Keyring(), memory: UserDefaults = .standard,
    tell: @escaping () -> Void = { Phrases.updateAppShortcutParameters() }
  ) {
    (self.ring, self.memory, self.tell) = (ring, memory, tell)
  }

  /// Does what the person wants, and gives what Siri says then. `ask` puts a
  /// question to the person, and it throws after a no.
  ///
  /// Nothing goes out twice. An Off that comes later than the person thinks could
  /// end a film that somebody has started meanwhile.
  func push(
    _ key: Key, _ turn: Key.Turn?, ask: (String) async throws -> Void
  ) async throws -> String {
    // The Off of a room can do nothing else, so it has no turn.
    let turn = key.isOff ? nil : turn
    var yes: String?
    while true {
      switch await ring.ask(key, { try await Door.push(key, turn, saidYesTo: yes, at: $0) }) {
      case .done(let words): return words
      case .asks(let question):
        try await ask(question)
        yes = question
      case .failed(let words): throw Trouble(words: words)
      case nil: throw Trouble(words: Silence.down.words)
      }
    }
  }

  /// Takes a whole sentence to Orac, and gives what Orac says then. `ask` puts a
  /// question of Orac to the person, and it throws when they have not said yes.
  ///
  /// Siri is a model too, and it can write these words. So Orac never takes a yes from
  /// them, and only the answer to `ask` is one.
  func ask(_ words: String, ask: (String) async throws -> Void) async throws -> String {
    guard Talk.isAllowed(in: memory) else { throw Trouble.notAllowed }
    guard let house = ring.last else { throw Trouble.noHouse }
    var speech = Door.Speech.words(words)
    while true {
      switch await answer(to: speech, in: house) {
      case .done(let words): return words
      case .asks(let question):
        do {
          try await ask(question)
          speech = .yes(to: question)
        } catch let end where Self.isNo(end) {
          // The rest of the sentence still goes on, so Orac has to hear it.
          speech = .no(to: question)
        }
      case .failed(let words): throw Trouble(words: words)
      case nil: throw Trouble(words: Silence.down.words)
      }
    }
  }

  /// iOS puts the app to sleep while a question waits for the person. Who stops Siri then
  /// has not said no. The app hears of it only when it wakes again, eg for their next
  /// sentence, and a no would come in between. In Orac, such a question ends by itself.
  static func isNo(_ end: any Error) -> Bool {
    let why = (end as? CocoaError)?.code
    return why != .xpcConnectionInvalid && why != .xpcConnectionInterrupted
  }

  private func answer(to speech: Door.Speech, in house: House) async -> Door.Words? {
    await ring.ask(house) {
      try await Door.ask(speech, in: talk, of: house) ?? .failed(Trouble.noAnswer.words)
    }
  }

  /// The name of the conversation. Orac has a chat for it, and forgets that one some quiet
  /// minutes after the last sentence. So "And the lamp too" works, also when iOS has ended
  /// the app meanwhile. And Orac still knows what Siri has heard in it.
  private var talk: String {
    if let name = memory.string(forKey: Self.talk) { return name }
    let name = UUID().uuidString
    memory.set(name, forKey: Self.talk)
    return name
  }
  private static let talk = "siri"

  /// Siri understands only the names that the app has given to it, and the app
  /// cannot know which ones Siri still has, eg on a new phone. So it gives them all
  /// after each start, and again when they have changed.
  func learn() async {
    let now = await ring.names(Name.Kind.allCases)
    if now != names { tell() }
    names = now
  }
}

/// What a person can say. Siri takes one name in each phrase, and each phrase must
/// have the name of the app.
struct Phrases: AppShortcutsProvider {
  /// Siri takes at most 1000 phrases from an app, and each name counts in each of
  /// the 11 phrases here. Apple does not say if it counts again with the other name
  /// of the app (`Info.plist`), so there is room for both.
  static let mostNames = 1000 / 11 / 2
  static let shortcutTileColor = ShortcutTileColor.yellow

  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: StartActivity(),
      phrases: [
        "\(\.$activity) with \(.applicationName)",
        "Start \(\.$activity) with \(.applicationName)",
        "Ask \(.applicationName) to \(\.$activity)",
      ],
      shortTitle: "Start", systemImageName: "play.fill")
    AppShortcut(
      intent: TurnOn(),
      phrases: [
        "Turn on \(\.$thing) with \(.applicationName)",
        "Turn on the \(\.$thing) with \(.applicationName)",
        "Turn the \(\.$thing) on with \(.applicationName)",
        "Ask \(.applicationName) to turn on the \(\.$thing)",
      ],
      shortTitle: "Turn On", systemImageName: "lightbulb.fill")
    AppShortcut(
      intent: TurnOff(),
      phrases: [
        "Turn off \(\.$thing) with \(.applicationName)",
        "Turn off the \(\.$thing) with \(.applicationName)",
        "Turn the \(\.$thing) off with \(.applicationName)",
        "Ask \(.applicationName) to turn off the \(\.$thing)",
      ],
      shortTitle: "Turn Off", systemImageName: "power")
  }
}

// MARK: What Siri does

struct StartActivity: AppIntent {
  static let title: LocalizedStringResource = "Start"
  static let supportedModes: IntentModes = .background
  static var parameterSummary: some ParameterSummary { Summary("Start \(\.$activity)") }

  @Parameter(title: "Activity", requestValueDialog: "Which one?") var activity: Activity

  func perform() async throws -> some IntentResult & ProvidesDialog {
    .result(dialog: try await push(activity, $activity, nil))
  }
}

struct TurnOn: AppIntent {
  static let title: LocalizedStringResource = "Turn On"
  static let supportedModes: IntentModes = .background
  static var parameterSummary: some ParameterSummary { Summary("Turn on \(\.$thing)") }

  @Parameter(title: "Name", requestValueDialog: "Which one?") var thing: Thing

  func perform() async throws -> some IntentResult & ProvidesDialog {
    .result(dialog: try await push(thing, $thing, .on))
  }
}

struct TurnOff: AppIntent {
  static let title: LocalizedStringResource = "Turn Off"
  static let supportedModes: IntentModes = .background
  static var parameterSummary: some ParameterSummary { Summary("Turn off \(\.$thing)") }

  @Parameter(title: "Name", requestValueDialog: "Which one?") var thing: RoomOrThing

  func perform() async throws -> some IntentResult & ProvidesDialog {
    .result(dialog: try await push(thing, $thing, .off))
  }
}

/// All that a person wants of Orac, in one sentence. The three actions above know only
/// names, and this one takes any words to Orac's chat.
struct AskOrac: AppIntent {
  static let title: LocalizedStringResource = "Ask Orac"
  static let description = IntentDescription(
    """
    Takes a whole sentence to Orac, the assistant of your home. Orac turns on lights, TVs and \
    other devices, and it knows your alarms and your shopping list. It asks before it turns a \
    room off, and it says what it has done.
    """, resultValueName: "Answer")
  static let supportedModes: IntentModes = .background
  static var parameterSummary: some ParameterSummary { Summary("Ask Orac \(\.$words)") }

  @Parameter(
    title: "Sentence",
    description: """
      All that the person wants of Orac, word for word as they said it, with the names of \
      rooms and devices that they used.
      """,
    requestValueDialog: "What do you want to ask?")
  var words: String

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
    // A part of the sentence can be done also when the rest did not work.
    defer { Keyring.showAgain() }
    let words = try await Siri.shared.ask(words) { question in
      try await requestConfirmation(actionName: .yesOrNo, dialog: "\(question)")
    }
    return .result(value: words, dialog: "\(words)")
  }
}

extension AppIntent {
  @MainActor fileprivate func push<Entity: Spoken>(
    _ entity: Entity, _ parameter: IntentParameter<Entity>, _ turn: Key.Turn?
  ) async throws -> IntentDialog {
    var name = entity.name
    if name.keys.count > 1 {
      let choice = try await parameter.requestDisambiguation(
        among: name.choices.map(Entity.init),
        dialog: name.isOneInARoom ? "In which room?" : "Which one?")
      name = choice.name
    }
    let words = try await Siri.shared.push(name.keys[0], turn) { question in
      try await requestConfirmation(actionName: .yesOrNo, dialog: "\(question)")
    }
    Keyring.showAgain()
    return "\(words)"
  }
}

extension ConfirmationActionName {
  fileprivate static var yesOrNo: Self {
    .custom(acceptLabel: "Yes", acceptAlternatives: [], denyLabel: "No", denyAlternatives: [])
  }
}

// MARK: What Siri understands

/// A name in one of the phrases.
protocol Spoken: AppEntity where ID == String {
  static var kind: Name.Kind { get }
  var name: Name { get }
  init(_ name: Name)
}

extension Spoken {
  var id: String { name.id }

  var displayRepresentation: DisplayRepresentation {
    let (key, words) = (name.keys[0], name.words)
    let isClear = name.keys.count > 1 || words.localizedStandardContains(key.room)
    return .init(
      title: "\(words)", subtitle: isClear ? nil : "\(key.room)",
      image: .init(systemName: key.picture), synonyms: name.also.map { "\($0)" })
  }
}

struct Activity: Spoken {
  static let kind = Name.Kind.activities
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Activity"
  static let defaultQuery = ActivityQuery()
  let name: Name
  init(_ name: Name) { self.name = name }
}

struct Thing: Spoken {
  static let kind = Name.Kind.things
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Light, Plug, or Group"
  static let defaultQuery = ThingQuery()
  let name: Name
  init(_ name: Name) { self.name = name }
}

struct RoomOrThing: Spoken {
  static let kind = Name.Kind.offs
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Room, Light, Plug, or Group"
  static let defaultQuery = RoomOrThingQuery()
  let name: Name
  init(_ name: Name) { self.name = name }
}

protocol SpokenQuery: EntityStringQuery where Entity: Spoken, Result == [Entity] {}

extension SpokenQuery {
  func entities(for ids: [String]) async -> [Entity] {
    await Keyring().names(Entity.kind, with: ids).map(Entity.init)
  }

  func suggestedEntities() async -> [Entity] {
    await Keyring().names(Entity.kind).map(Entity.init)
  }

  func entities(matching words: String) async throws -> [Entity] {
    await Keyring().names(Entity.kind)
      .filter { ([$0.words] + $0.also).contains { $0.localizedStandardContains(words) } }
      .map(Entity.init)
  }
}

struct ActivityQuery: SpokenQuery { typealias Entity = Activity }
struct ThingQuery: SpokenQuery { typealias Entity = Thing }
struct RoomOrThingQuery: SpokenQuery { typealias Entity = RoomOrThing }
