import Foundation

/// What the app asks an Orac without a page (`OracWeb.AppController`). When the person
/// is not at home, only a house with a public name answers here.
enum Door {
  /// A house, with its keys as they are at this moment.
  struct Sight {
    let house: House
    let rooms: [Key.Room]
  }

  enum Answer: Equatable {
    /// The state after the push. `nil` says that Orac does not know it.
    case done(Key.State?)
    /// A person has to say yes first. Nothing has happened yet.
    case asks
  }

  /// What Siri says of a push, or of a whole sentence.
  enum Words: Equatable {
    case done(String)
    /// A person has to say yes first. Nothing of the question has happened yet.
    case asks(String)
    /// Orac, or the thing, did not do it.
    case failed(String)
  }

  /// What a person asks of Orac through Siri. A yes and a no are their own answer to a
  /// question. With it goes all that Orac has said, word for word.
  enum Speech {
    case words(String)
    case yes(to: String)
    case no(to: String)

    fileprivate var parts: [String: String] {
      switch self {
      case .words(let words): ["words": words]
      case .yes(let question): ["yes": question]
      case .no(let question): ["no": question]
      }
    }
  }

  /// What this house says of itself. In another network, another computer can have its
  /// address, and that one says nothing here.
  static func look(
    for house: House.ID, at address: Address, by line: URLSession
  ) async -> Sight? {
    let sight = await look(at: address, by: line)
    return sight?.house.id == house ? sight : nil
  }

  /// What the house at this address says of itself, whichever it is.
  static func look(at address: Address, by line: URLSession) async -> Sight? {
    guard let said: Said = try? await answer(to: question(address, "app/house"), by: line) else {
      return nil
    }
    let rooms = (said.rooms ?? []).map { room in
      let keys = room.keys.map { $0.now(in: room, of: said.id) }
      return Key.Room(id: .init(house: said.id, path: room.id), name: room.name, keys: keys)
    }
    let about = House.About(id: said.id, name: said.name)
    return Sight(house: House(about: about, address: address), rooms: rooms)
  }

  /// What the house says of itself that is at one of these addresses. All of them hear the
  /// question at the same time. When more than one answers, the first on the list counts.
  static func look(at addresses: [Address], by line: URLSession) async -> Sight? {
    let questions = addresses.map { address in Task { await look(at: address, by: line) } }
    defer { for question in questions { question.cancel() } }
    for question in questions { if let sight = await question.value { return sight } }
    return nil
  }

  /// Without a turn, a push does what a push on the tile does. `nil` says that Orac does
  /// not take it, eg because the file of the thing is gone. It throws when nobody
  /// answers.
  static func push(_ key: Key, _ turn: Key.Turn?, at address: Address) async throws -> Answer? {
    let hand = ["by": "hand"]
    let said: Said.Thing? = try await push(key.path, of: key.house, turn, hand, at: address)
    return said.map { $0.asks == true ? .asks : .done($0.now) }
  }

  /// A push that a person asks of Siri. After a question, `yes` is the one to which
  /// they have said yes.
  static func push(
    _ key: Key, _ turn: Key.Turn?, saidYesTo yes: String?, at address: Address
  ) async throws -> Words? {
    let siri = ["by": "siri", "yes": yes]
    let said: Said.Thing? = try await push(key.path, of: key.house, turn, siri, at: address)
    guard let said, let words = said.says else { return nil }
    // With a question comes the state of the thing now. That can still be "failed", from
    // the push before.
    if said.asks == true { return .asks(words) }
    return said.now == .failed || said.now == .noAnswer ? .failed(words) : .done(words)
  }

  /// Takes this to a chat of Orac, as a voice assistant does. `talk` is the name of the
  /// conversation. `nil` says that Orac has no answer to it, eg because it is older than
  /// this app. It throws when nobody answers.
  static func ask(_ speech: Speech, in talk: String, of house: House) async throws -> Words? {
    let asked = ["house": house.id, "talk": talk].merging(speech.parts) { $1 }
    let said: Said.Speech? = try await tell(
      asked, to: house.id, at: house.address, "app/ask", by: thoughtful)
    guard let said else { return nil }
    if said.asks == true { return .asks(said.says) }
    return said.failed == true ? .failed(said.says) : .done(said.says)
  }

  /// What a house says when a person wants something for which their phone has to
  /// sign.
  enum Signs: Equatable {
    case order(Order)
    /// The house does not trust this phone. It still says what the thing is called.
    case stranger(name: String?, room: String?)
  }

  /// `phone` is the id that this phone has on the list of the house. `nil` says that
  /// no answer came.
  static func order(for thing: String, by phone: String?, in house: House) async -> Signs? {
    let hand = ["by": "hand", "phone": phone]
    let said: Said.Signs? = try? await push(thing, of: house.id, nil, hand, at: house.address)
    guard let said else { return nil }
    if said.error == "phone" { return .stranger(name: said.name, room: said.room) }
    return said.signs.map(Signs.order)
  }

  private static func push<Words: Decodable>(
    _ thing: String, of house: House.ID, _ turn: Key.Turn?, _ who: [String: String?],
    at address: Address
  ) async throws -> Words? {
    var push = ["house": house, "id": thing].merging(who.compactMapValues { $0 }) { $1 }
    push["turn"] = turn?.rawValue
    return try await tell(push, to: house, at: address, "app/push")
  }

  /// What comes after an order with its signature, line by line. It stays open as
  /// long as somebody reads it, eg while a person looks through a camera.
  static func lines(
    after order: some Encodable, in house: House
  ) async throws -> AsyncLineSequence<URLSession.AsyncBytes> {
    guard await look(for: house.id, at: house.address, by: open) != nil else {
      throw URLError(.cannotConnectToHost)
    }
    let (bytes, answer) = try await open.bytes(for: post(order, house.address, "app/answer"))
    guard let place = answer.url, Origin(place) == house.address.origin else {
      throw URLError(.badServerResponse)
    }
    return bytes.lines
  }

  /// What a house says to a phone that wants its trust.
  enum Trust: Equatable {
    /// The id that this phone has on the list now.
    case phone(String)
    case no(String)
  }

  /// `nil` says that no answer came.
  static func trust(_ request: some Encodable, in house: House) async -> Trust? {
    let said: Said.Trust? = try? await tell(
      request, to: house.id, at: house.address, "app/trust")
    return said?.phone.map(Trust.phone) ?? said?.error.map(Trust.no)
  }

  /// The app asks which house is there right before it sends something. So another
  /// computer hears nothing of it.
  private static func tell<Words: Decodable>(
    _ words: some Encodable, to house: House.ID, at address: Address, _ path: String,
    by line: URLSession = patient
  ) async throws -> Words? {
    guard await look(for: house, at: address, by: patient) != nil else {
      throw URLError(.cannotConnectToHost)
    }
    return try await answer(to: post(words, address, path), by: line)
  }

  /// An Orac at home answers in a few milliseconds. So who looks for one waits for
  /// a second at most.
  static let quick = line(1)
  /// The Wi-Fi of a phone in a pocket can need a moment.
  static let calm = line(2)
  /// Orac waits for up to two seconds until a thing has done it, and only then it
  /// answers.
  private static let patient = line(5)
  /// Claude thinks about a sentence, and can search the web for it. Orac answers after 25
  /// seconds in any case, and iOS gives the app 30 for all of it.
  static let thought: TimeInterval = 28
  private static let thoughtful = line(thought)
  /// In an answer that stays open, an empty line comes every two seconds. So a
  /// house that says nothing for this long has gone.
  private static let open = line(12, staysOpen: true)

  private static func line(_ seconds: TimeInterval, staysOpen: Bool = false) -> URLSession {
    let settings = URLSessionConfiguration.ephemeral
    settings.timeoutIntervalForRequest = seconds
    if !staysOpen { settings.timeoutIntervalForResource = seconds }
    settings.httpMaximumConnectionsPerHost = Address.ports.count
    return URLSession(configuration: settings)
  }

  private static func question(_ address: Address, _ path: String) -> URLRequest {
    var question = URLRequest(url: address.url.appending(path: path))
    question.setValue("1", forHTTPHeaderField: "x-orac-app")
    return question
  }

  private static func post(
    _ words: some Encodable, _ address: Address, _ path: String
  ) -> URLRequest {
    var question = question(address, path)
    question.httpMethod = "POST"
    question.setValue("application/json", forHTTPHeaderField: "content-type")
    question.httpBody = try? JSONEncoder().encode(words)
    return question
  }

  /// An answer that comes from another place does not count. `nil` says that Orac has
  /// answered, but not with these words, eg with a No.
  private static func answer<Words: Decodable>(
    to question: URLRequest, by line: URLSession
  ) async throws -> Words? {
    let (said, answer) = try await line.data(for: question)
    guard let asked = question.url, let place = answer.url, Origin(place) == Origin(asked) else {
      throw URLError(.badServerResponse)
    }
    return try? JSONDecoder().decode(Words.self, from: said)
  }
}

/// What a person wants of a thing for which their phone has to sign, eg to look
/// through a camera. Orac has written it down, and does it when the signature is
/// there.
struct Order: Decodable, Equatable {
  /// It works once, and not for long.
  let number: String
  /// A verb and the thing, eg `look home/porch/front-door`.
  let order: String
  /// What the thing is called. The person sees it, and the phone signs it.
  let name: String
  let room: String?
  /// Some cameras want this in the offer for their picture.
  let channel: String?
}

/// The words of `OracWeb.AppController`. An Orac that is older than the keys has
/// no rooms in its answer.
private struct Said: Decodable {
  struct Room: Decodable {
    let id: String
    let name: String
    let keys: [Thing]
  }

  struct Thing: Decodable {
    let id: String
    let name: String
    let `is`: [String]
    let state: String?
    let asks: Bool?
    let says: String?

    var now: Key.State? { state.flatMap(Key.State.init) }

    func now(in room: Room, of house: String) -> Key.Now {
      let key = Key(
        house: house, path: id, name: name, room: room.name, roomPath: room.id, types: self.is)
      return .init(key: key, state: now)
    }
  }

  struct Speech: Decodable {
    let says: String
    let asks: Bool?
    let failed: Bool?
  }

  struct Trust: Decodable {
    let phone: String?
    let error: String?
  }

  struct Signs: Decodable {
    let signs: Order?
    let error: String?
    let name: String?
    let room: String?
  }

  let id: String
  let name: String
  let rooms: [Room]?
}
