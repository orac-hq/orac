import Foundation
import WebKit

/// Where a page comes from. The pages of one house all have the same origin.
struct Origin: Equatable {
  let scheme: String
  let host: String
  let port: Int

  private init?(scheme: String?, host: String?, port: Int?) {
    guard
      let scheme = scheme?.lowercased(), let usual = ["http": 80, "https": 443][scheme],
      let host = host?.lowercased(), !host.isEmpty
    else { return nil }
    (self.scheme, self.host, self.port) = (scheme, host, port ?? usual)
  }

  init?(_ url: URL) { self.init(scheme: url.scheme, host: url.host(), port: url.port) }

  @MainActor init?(_ page: WKSecurityOrigin) {
    self.init(scheme: page.protocol, host: page.host, port: page.port == 0 ? nil : page.port)
  }
}

/// The address of an Orac.
struct Address: Codable, Hashable {
  /// Orac takes one of these ports. A person who types an address without a port
  /// means the first one.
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
}
