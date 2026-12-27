import CryptoKit
import XCTest

@testable import Orac

extension PhoneKey {
  /// A key that asks nobody for their face.
  init(_ key: P256.Signing.PrivateKey, sealed: Data = Data("sealed".utf8)) {
    self.init(open: key.publicKey.x963Representation, sealed: sealed) {
      try key.signature(for: $0).derRepresentation
    }
  }
}

extension TrustLink {
  /// The one that each link of the tests has.
  static let madeUpCode = "4_hLTSPPw4PsbJHCAmosiQ"

  /// The link of a house, as its QR code has it.
  static func to(_ house: House.ID, at address: Address? = nil) throws -> TrustLink {
    var link = URLComponents()
    (link.scheme, link.host) = ("com.geodica.orac.test", "trust")
    let place = address?.origin.map { "\($0.host):\($0.port)" }
    link.queryItems = [
      .init(name: "house", value: house), .init(name: "code", value: madeUpCode),
    ]
    if let place { link.queryItems?.append(.init(name: "at", value: place)) }
    return try XCTUnwrap(TrustLink(try XCTUnwrap(link.url)))
  }
}
