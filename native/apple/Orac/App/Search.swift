import Foundation
import Network

/// What the app sees on the home network.
enum Sight: Sendable {
  /// All computers that have a Home Assistant.
  case computers([any Computer])
  /// False after a No to Apple's question about the home network, and also
  /// while that question is on the screen.
  case isAllowed(Bool)
}

/// Orac runs beside Home Assistant, and Home Assistant announces itself on the
/// home network. So the app looks for these computers.
protocol Nearby: Sendable {
  /// Gives what it sees, and gives it again after each change.
  func look() -> AsyncStream<Sight>
}

protocol Computer: Sendable {
  /// Its number on the home network, eg `192.0.2.7`. It can get another one at
  /// any time, and that is no new sight. So the app asks for it each time.
  func number() async -> String?
}

struct HomeNetwork: Nearby {
  func look() -> AsyncStream<Sight> {
    AsyncStream { sights in
      let browser = NetworkBrowser(for: .bonjour("_home-assistant._tcp"))
      browser.onStateUpdate { _, state in
        switch state {
        case .ready: sights.yield(.isAllowed(true))
        case .waiting(.dns(DNSServiceErrorType(kDNSServiceErr_PolicyDenied))):
          sights.yield(.isAllowed(false))
        default: break
        }
      }
      let looking = Task {
        defer { sights.finish() }
        try await browser.run { sights.yield(.computers($0.map(\.nwEndpoint))) }
      }
      sights.onTermination = { _ in looking.cancel() }
    }
  }
}

extension NWEndpoint: Computer {
  /// A computer announces only its name. A short connection to it shows its
  /// number.
  func number() async -> String? {
    let parameters = NWParameters.tcp
    let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options
    ip?.version = .v4
    let connection = NWConnection(to: self, using: parameters)
    // One that has gone stays announced for up to an hour.
    let limit = Task {
      try await Task.sleep(for: .seconds(1))
      connection.cancel()
    }
    defer {
      limit.cancel()
      connection.cancel()
    }

    let states = AsyncStream { states in
      connection.stateUpdateHandler = { states.yield($0) }
      connection.start(queue: .global())
    }
    for await state in states {
      switch state {
      case .ready:
        guard case .hostPort(.ipv4(let number), _) = connection.currentPath?.remoteEndpoint
        else { return nil }
        return number.rawValue.map(String.init).joined(separator: ".")
      case .waiting, .failed, .cancelled: return nil
      default: break
      }
    }
    return nil
  }
}

extension [any Computer] {
  /// One that has gone has no number, and it holds up nobody.
  func numbers() async -> Set<String> {
    await withTaskGroup { group in
      for computer in self { group.addTask { await computer.number() } }
      return await group.reduce(into: []) { if let number = $1 { $0.insert(number) } }
    }
  }
}

extension House {
  /// The houses at these addresses. A house can answer at two of them, eg at its
  /// name and at its number. Then the first one counts.
  static func at(_ addresses: [Address]) async -> [House] {
    let answers = await withTaskGroup { group in
      for (place, address) in addresses.enumerated() {
        group.addTask { (place, await at(address)) }
      }
      return await group.reduce(into: [Int: House]()) { $0[$1.0] = $1.1 }
    }
    return answers.sorted { $0.key < $1.key }.map(\.value).reduce(into: []) { houses, house in
      if !houses.contains(where: { $0.id == house.id }) { houses.append(house) }
    }
  }

  /// An Orac at home answers in a few milliseconds, so nobody waits for longer
  /// than a second.
  private static func at(_ address: Address) async -> House? {
    var question = URLRequest(url: address.url.appending(path: "app/house"))
    question.setValue("1", forHTTPHeaderField: "x-orac-app")
    guard let (said, answer) = try? await line.data(for: question),
      let place = answer.url, Origin(place) == address.origin,
      let about = try? JSONDecoder().decode(About.self, from: said)
    else { return nil }
    return House(about: about, address: address)
  }

  private static let line = {
    let settings = URLSessionConfiguration.ephemeral
    settings.timeoutIntervalForRequest = 1
    settings.timeoutIntervalForResource = 1
    settings.httpMaximumConnectionsPerHost = Address.ports.count
    return URLSession(configuration: settings)
  }()
}
