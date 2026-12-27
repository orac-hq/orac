import Network
import Synchronization
import XCTest

@testable import Orac

/// A made-up Orac on this Mac. It gives each path the answer that a test sets,
/// and it records what it was asked for. It is also a proxy that leads each
/// name to itself.
final class MadeUpOrac: Sendable {
  enum Answer: Sendable {
    case page(String, after: Duration = .zero)
    /// A page that comes in two parts, each after this time. With the second one, it
    /// says that it is there. Nobody sees the page of a test, so WebKit gives it next
    /// to nothing of a busy Mac once all of it is there. While it still comes, it
    /// gets enough.
    case slowPage(Duration)
    case json(String, status: Int = 200)
    case status(Int)
    case moved(to: String)
    /// It takes the question and says nothing.
    case nothing
    /// It stays open after these lines. More of them come with `say`.
    case lines([String])

    /// What an Orac says to the app when it asks which house this is.
    static func house(_ id: String, name: String = "Home", rooms: String = "[]") -> Answer {
      .json(#"{"id": "\#(id)", "name": "\#(name)", "rooms": \#(rooms)}"#)
    }
  }

  /// A page that says that it is there, as each page of Orac does.
  static let page = Answer.page(ready)
  private static let ready = """
    <script>
      const say = word => webkit.messageHandlers.orac.postMessage({word})
      say("ready")
    </script>
    """
  private static let start = "<!doctype html><title>Orac</title>"

  /// A page that says that it is there only after this many milliseconds.
  static func page(saysReadyAfter time: Int) -> String {
    """
    <script>
      setTimeout(() => webkit.messageHandlers.orac.postMessage({word: "ready"}), \(time))
    </script>
    """
  }

  private struct State {
    var asked: [String] = []
    var bodies: [Data] = []
    /// Each path has a line of them, and the last one stays.
    var answers: [String: [Answer]]
    var usual: Answer
    /// The answers that are still open.
    var open: [ObjectIdentifier: NWConnection] = [:]

    mutating func next(for path: String) -> Answer {
      guard let line = answers[path], let first = line.first else { return usual }
      if line.count > 1 { answers[path] = Array(line.dropFirst()) }
      return first
    }
  }

  private let listener: NWListener
  private let state: Mutex<State>

  init(_ usual: Answer = page, _ answers: [String: Answer] = [:]) throws {
    let house = ["/app/house": Answer.house("made-up")]
    let all = house.merging(answers) { $1 }
    state = Mutex(State(answers: all.mapValues { [$0] }, usual: usual))
    let local = NWParameters.tcp
    local.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    listener = try NWListener(using: local)
  }

  /// A page that also says which house it is of, and notes what the app says to it.
  static func page(of id: String, name: String = "Home") -> Answer {
    .page(
      """
      <script>
        const say = (word, more) => webkit.messageHandlers.orac.postMessage({word, ...more})
        const ready = () => say("ready", {house: {id: "\(id)", name: "\(name)"}})
        window.can = []
        addEventListener("orac:can", ({detail}) => can.push(detail.words))
        window.asks = []
        addEventListener("orac:ask", ({detail}) => asks.push(detail))
        ready()
      </script>
      """)
  }

  /// An Orac that says which house it is of, on its page and to the app. `rooms`
  /// has the keys, as Orac says them.
  convenience init(house id: String, name: String = "Home", rooms: String = "[]") throws {
    let house = Answer.house(id, name: name, rooms: rooms)
    try self.init(Self.page(of: id, name: name), ["/app/house": house])
  }

  /// Its address, as a person types it.
  func start() async throws -> String {
    let ready = AsyncThrowingStream<UInt16, any Error> { events in
      listener.stateUpdateHandler = { [listener] state in
        switch state {
        case .ready:
          events.yield(listener.port?.rawValue ?? 0)
          events.finish()
        case .failed(let why), .waiting(let why): events.finish(throwing: why)
        default: break
        }
      }
    }
    listener.newConnectionHandler = { [weak self] connection in
      connection.start(queue: .global())
      self?.read(connection, Data())
    }
    listener.start(queue: .global())
    for try await port in ready { return "127.0.0.1:\(port)" }
    throw CancellationError()
  }

  func stop() { listener.cancel() }

  /// From now on, each path gets this answer. Without one of its own, a path gets
  /// the usual one again.
  func answer(_ usual: Answer) { state.withLock { $0.usual = usual } }
  func answer(_ path: String, _ answers: Answer...) {
    state.withLock { $0.answers[path] = answers }
  }

  /// The paths, in the order of the questions.
  var asked: [String] { state.withLock { $0.asked } }
  /// Only those of the pages.
  var pages: [String] { asked.filter { !$0.hasPrefix("/app/") } }

  /// What came with the questions that brought something, eg a push.
  var pushes: [[String: String]] {
    get throws {
      let bodies = state.withLock { $0.bodies }
      return try bodies.map { try JSONDecoder().decode([String: String].self, from: $0) }
    }
  }

  /// Another line of each answer that is still open.
  func say(_ line: String) {
    for connection in state.withLock({ $0.open.values }) {
      connection.send(content: Data((line + "\n").utf8), completion: .idempotent)
    }
  }

  /// Ends them.
  func hangUp() {
    for connection in state.withLock({ $0.open.values }) { end("", on: connection) }
  }

  /// How many answers are still open. The app can end them too.
  var open: Int { state.withLock { $0.open.count } }

  private func read(_ connection: NWConnection, _ before: Data) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) {
      [weak self] data, _, isDone, _ in
      let all = before + (data ?? Data())
      if let end = all.firstRange(of: Data("\r\n\r\n".utf8)),
        case let head = String(decoding: all[..<end.lowerBound], as: UTF8.self),
        case let body = all[end.upperBound...], body.count >= Self.length(of: head)
      {
        let words = head.split(separator: " ")
        if words.first == "CONNECT" {
          let yes = Data("HTTP/1.1 200 -\r\n\r\n".utf8)
          connection.send(content: yes, completion: .contentProcessed { _ in })
          self?.read(connection, Data())
        } else {
          let path = words.count > 1 ? String(words[1]) : ""
          // Orac tells nobody but the app which house it is.
          let isApp = head.lowercased().contains("\r\nx-orac-app: ")
          if !body.isEmpty { self?.state.withLock { $0.bodies.append(Data(body)) } }
          self?.reply(to: path.hasPrefix("/app/") && !isApp ? "a stranger" : path, on: connection)
        }
      } else if isDone {
        connection.cancel()
      } else {
        self?.read(connection, all)
      }
    }
  }

  /// How much comes after the head.
  private static func length(of head: String) -> Int {
    let name = "content-length: "
    let line = head.lowercased().split(whereSeparator: \.isNewline).first { $0.hasPrefix(name) }
    return line.flatMap { Int($0.dropFirst(name.count)) } ?? 0
  }

  private func reply(to path: String, on connection: NWConnection) {
    let answer = state.withLock { state in
      state.asked.append(path)
      return state.next(for: path)
    }
    switch answer {
    case .nothing: break
    case .status(let status): send(status, "", on: connection)
    case .moved(let place): send(303, "", "Location: \(place)\r\n", on: connection)
    case .json(let said, let status): send(status, said, on: connection)
    case .lines(let lines):
      state.withLock { $0.open[ObjectIdentifier(connection)] = connection }
      untilItEnds(connection)
      let start = "HTTP/1.1 200 -\r\nContent-Type: application/x-ndjson\r\n\r\n"
      let all = lines.map { $0 + "\n" }.joined()
      connection.send(content: Data((start + all).utf8), completion: .idempotent)
    case .page(let html, let time):
      Task {
        try? await Task.sleep(for: time)
        send(200, Self.start + html, on: connection)
      }
    case .slowPage(let time):
      Task {
        try? await Task.sleep(for: time)
        let first = Self.head(200, Self.start + Self.ready) + Self.start
        connection.send(content: Data(first.utf8), completion: .idempotent)
        try? await Task.sleep(for: time)
        end(Self.ready, on: connection)
      }
    }
  }

  /// Nothing more comes from the app, so whatever comes is the end.
  private func untilItEnds(_ connection: NWConnection) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 1) { [weak self] _, _, _, _ in
      self?.state.withLock { _ = $0.open.removeValue(forKey: ObjectIdentifier(connection)) }
      connection.cancel()
    }
  }

  private func send(
    _ status: Int, _ body: String, _ more: String = "", on connection: NWConnection
  ) { end(Self.head(status, body, more) + body, on: connection) }

  private static func head(_ status: Int, _ body: String, _ more: String = "") -> String {
    """
    HTTP/1.1 \(status) -\r
    Content-Type: text/html; charset=utf-8\r
    Content-Length: \(body.utf8.count)\r
    Connection: close\r
    \(more)\r\n
    """
  }

  private func end(_ text: String, on connection: NWConnection) {
    connection.send(
      content: Data(text.utf8), isComplete: true,
      completion: .contentProcessed { _ in connection.cancel() })
  }
}

/// A house with a made-up Orac.
struct Place {
  let orac: MadeUpOrac
  let house: House
  var port: Int { house.address.origin?.port ?? 0 }
}

extension XCTestCase {
  @MainActor func place(
    _ id: String, name: String = "Home", rooms: String = "[]"
  ) async throws -> Place {
    let orac = try MadeUpOrac(house: id, name: name, rooms: rooms)
    addTeardownBlock { orac.stop() }
    let typed = try await orac.start()
    let address = try XCTUnwrap(Address(typed: typed))
    return Place(orac: orac, house: House(about: .init(id: id, name: name), address: address))
  }
}
