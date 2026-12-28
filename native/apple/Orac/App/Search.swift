import Foundation
import Network
import OSLog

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

/// A computer with a Home Assistant. A test has made-up ones.
protocol Computer: Sendable {
  /// Its number on the home network, eg `192.0.2.7`. It can get another one at
  /// any time, and that is no new sight. So the app asks for it each time.
  func number() async -> String?
}

/// The network that this device is on, seen with Apple's own search. The first search
/// brings Apple's question, because a person has to let the app look there.
struct HomeNetwork: Nearby {
  /// The name that Home Assistant has on the network. The system finds only the names
  /// that are in `Info.plist` too.
  static let service = "_home-assistant._tcp"

  func look() -> AsyncStream<Sight> {
    AsyncStream { sights in
      let browser = NetworkBrowser(for: .bonjour(Self.service))
      browser.onStateUpdate { _, state in
        switch state {
        case .ready: sights.yield(.isAllowed(true))
        case .waiting(.dns(DNSServiceErrorType(kDNSServiceErr_PolicyDenied))):
          sights.yield(.isAllowed(false))
        case .waiting(let why): Self.log(why)
        default: break
        }
      }
      let looking = Task {
        defer { sights.finish() }
        do {
          try await browser.run { sights.yield(.computers($0.map(\.nwEndpoint))) }
        } catch {
          if !Task.isCancelled { Self.log(error) }
        }
      }
      sights.onTermination = { _ in looking.cancel() }
    }
  }

  private static func log(_ why: any Error) {
    Logger().error("The search for Home Assistant did not work: \(why, privacy: .public)")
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
    // One that has gone stays announced for up to an hour. And on Wi-Fi, the
    // question for a number can get lost: the system asks again after a second.
    let limit = Task {
      try await Task.sleep(for: .seconds(2))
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

extension House {
  /// One round of questions: at each address that the app knows, and beside each
  /// Home Assistant. `isClosed` says that there is one, and that no Orac answers.
  ///
  /// The computers at home show themselves one after the other, and one that has
  /// gone says nothing for a while. So the round ends this long after its first
  /// house. Without a house, it waits for all.
  static func round(
    at known: [Address], beside computers: [any Computer], ports: [Int], toSettle: Duration
  ) async -> (houses: [House], isClosed: Bool) {
    // By the number of the computer. The addresses that the app knows come first.
    var found: [String: [House]] = [:]
    await withTaskGroup(of: [String: [House]]?.self) { group in
      group.addTask { ["": await at(known)] }
      for computer in computers {
        group.addTask {
          guard let number = await computer.number() else { return [:] }
          return [number: await at(ports.compactMap { Address(typed: "\(number):\($0)") })]
        }
      }
      for await part in group {
        guard let part else { break }
        found.merge(part) { first, _ in first }
        guard part.contains(where: { !$0.value.isEmpty }) else { continue }
        group.addTask {
          try? await Task.sleep(for: toSettle)
          return nil
        }
      }
      group.cancelAll()
    }
    // A house can answer at two addresses, eg at its name and at its number. Then
    // the first one counts.
    let houses = found.sorted { $0.key < $1.key }.flatMap(\.value).reduce(into: [House]()) {
      houses, house in
      if !houses.contains(where: { $0.id == house.id }) { houses.append(house) }
    }
    return (houses, houses.isEmpty && found.count > 1)
  }

  private static func at(_ addresses: [Address]) async -> [House] {
    let answers = await withTaskGroup { group in
      for (place, address) in addresses.enumerated() {
        group.addTask { (place, await Door.look(at: address, by: Door.quick)?.house) }
      }
      return await group.reduce(into: [Int: House]()) { $0[$1.0] = $1.1 }
    }
    return answers.sorted { $0.key < $1.key }.map(\.value)
  }
}
