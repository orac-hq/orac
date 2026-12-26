import Foundation

/// What the app asks an Orac without a page (`OracWeb.AppController`). Nobody
/// answers here when the person is not at home.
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

  /// What Siri says of a push.
  struct Words: Equatable {
    let words: String
    /// A person has to say yes first. Nothing has happened yet.
    let isQuestion: Bool
    /// The thing did not do it.
    let hasFailed: Bool
  }

  static func look(at address: Address, by line: URLSession) async -> Sight? {
    guard let said: Said = await answer(to: question(address, "app/house"), by: line) else {
      return nil
    }
    let rooms = (said.rooms ?? []).map { room in
      let keys = room.keys.map { $0.now(in: room, of: said.id) }
      return Key.Room(id: .init(house: said.id, path: room.id), name: room.name, keys: keys)
    }
    let about = House.About(id: said.id, name: said.name)
    return Sight(house: House(about: about, address: address), rooms: rooms)
  }

  /// Without a turn, a push does what a push on the tile does.
  static func push(_ key: Key, _ turn: Key.Turn?, at address: Address) async -> Answer? {
    let said = await push(key, turn, ["by": "hand"], at: address)
    return said.map { $0.asks == true ? .asks : .done($0.now) }
  }

  /// A push that a person asks of Siri. After a question, `yes` is the one to which
  /// they have said yes.
  static func push(
    _ key: Key, _ turn: Key.Turn?, saidYesTo yes: String?, at address: Address
  ) async -> Words? {
    let siri = ["by": "siri"].merging(yes.map { ["yes": $0] } ?? [:]) { $1 }
    guard let said = await push(key, turn, siri, at: address), let words = said.says else {
      return nil
    }
    let hasFailed = said.now == .failed || said.now == .noAnswer
    return Words(words: words, isQuestion: said.asks == true, hasFailed: hasFailed)
  }

  /// In another network, another computer can have this address, and it hears
  /// nothing of the key.
  private static func push(
    _ key: Key, _ turn: Key.Turn?, _ who: [String: String], at address: Address
  ) async -> Said.Thing? {
    guard await look(at: address, by: patient)?.house.id == key.house else { return nil }
    var push = ["house": key.house, "id": key.path].merging(who) { $1 }
    push["turn"] = turn?.rawValue
    return await answer(to: post(push, address, "app/push"), by: patient)
  }

  /// What a house says to a phone that wants its trust.
  enum Trust: Equatable {
    /// The id that this phone has on the list now.
    case phone(String)
    case no(String)
  }

  /// `nil` says that no answer came.
  static func trust(_ request: some Encodable, at address: Address) async -> Trust? {
    let said: Said.Trust? = await answer(to: post(request, address, "app/trust"), by: patient)
    return said?.phone.map(Trust.phone) ?? said?.error.map(Trust.no)
  }

  /// An Orac at home answers in a few milliseconds. So who looks for one waits for
  /// a second at most.
  static let quick = line(1)
  /// The Wi-Fi of a phone in a pocket can need a moment.
  static let calm = line(2)
  /// Orac waits for up to two seconds until a thing has done it, and only then it
  /// answers.
  static let patient = line(5)

  private static func line(_ seconds: TimeInterval) -> URLSession {
    let settings = URLSessionConfiguration.ephemeral
    settings.timeoutIntervalForRequest = seconds
    settings.timeoutIntervalForResource = seconds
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

  /// An answer that comes from another place does not count.
  private static func answer<Words: Decodable>(
    to question: URLRequest, by line: URLSession
  ) async -> Words? {
    guard let (said, answer) = try? await line.data(for: question),
      let asked = question.url, let place = answer.url, Origin(place) == Origin(asked)
    else { return nil }
    return try? JSONDecoder().decode(Words.self, from: said)
  }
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

  struct Trust: Decodable {
    let phone: String?
    let error: String?
  }

  let id: String
  let name: String
  let rooms: [Room]?
}
