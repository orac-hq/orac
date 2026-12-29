import Foundation
import Network

/// Where a page comes from. The pages of one house all have the same origin.
struct Origin: Equatable {
  let scheme: String
  let host: String
  let port: Int

  init?(scheme: String?, host: String?, port: Int?) {
    guard
      let scheme = scheme?.lowercased(), let usual = ["http": 80, "https": 443][scheme],
      let host = host?.lowercased(), !host.isEmpty
    else { return nil }
    (self.scheme, self.host, self.port) = (scheme, host, port ?? usual)
  }

  init?(_ url: URL) { self.init(scheme: url.scheme, host: url.host(), port: url.port) }
}

/// The address of an Orac. A person has typed it, the app has found it at home, or a link
/// has brought it. Only a link needs `isAtHome`: it can come from anybody.
struct Address: Codable, Hashable {
  /// Orac takes one of these ports. An address that a person has typed without a port
  /// gets the first one.
  static let ports = 4650...4659

  /// Its first page.
  let url: URL

  var origin: Origin? { Origin(url) }

  /// A person types a name or a number, eg `orac.example`. With `http://` or
  /// `https://` in front, the address counts as it is, also its port.
  init?(typed: String) {
    let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    let isWhole = typed.contains("://")
    let whole = isWhole ? typed : "http://" + typed
    guard var parts = URLComponents(string: whole, encodingInvalidCharacters: false) else {
      return nil
    }
    if !isWhole { parts.port = parts.port ?? Self.ports.lowerBound }
    (parts.user, parts.password, parts.query, parts.fragment) = (nil, nil, nil, nil)
    parts.path = "/"
    guard let url = parts.url, Origin(url) != nil else { return nil }
    self.url = url
  }

  /// All that a person can mean who types this. At a public name, Orac is at its own port,
  /// or a server with https stands in front of it. Https comes first, because nobody on the
  /// way can read or change what goes over it.
  static func all(typed: String) -> [Address] {
    guard let one = Address(typed: typed) else { return [] }
    if one.isAtHome || typed.contains("://") { return [one] }
    let secure = Address(typed: "https://" + typed.trimmingCharacters(in: .whitespacesAndNewlines))
    return [secure, one].compactMap { $0 }
  }

  /// Can only a home network have this name or number? Orac has the same rules
  /// (`OracWeb.AtHome`).
  var isAtHome: Bool {
    guard let host = origin?.host else { return false }
    // This also reads a number without its dots, as the system does.
    var number = in_addr()
    if inet_aton(host, &number) != 0 { return Self.isPrivate(UInt32(bigEndian: number.s_addr)) }
    if let long = IPv6Address(host) { return Self.isPrivate(long) }
    return !host.contains(".") || Self.endings.contains(where: host.hasSuffix)
  }

  private static let endings = [".local", ".internal", ".home.arpa", ".ts.net"]

  private static func isPrivate(_ number: UInt32) -> Bool {
    switch (number >> 24, number >> 16 & 0xFF) {
    case (10, _), (127, _), (169, 254), (172, 16...31), (192, 168): true
    // Those of Tailscale.
    case (100, 64...127): true
    default: false
    }
  }

  private static func isPrivate(_ long: IPv6Address) -> Bool {
    let first = long.rawValue.prefix(2).reduce(0) { $0 << 8 | Int($1) }
    return long == .loopback || (0xFC00...0xFDFF).contains(first)
      || (0xFE80...0xFEBF).contains(first)
  }
}
