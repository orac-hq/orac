import CryptoKit
import LocalAuthentication

/// A key of this phone for one house. One half goes onto the list of that house.
/// The other half signs, and it never leaves the phone.
struct PhoneKey: Sendable {
  /// The half for the house, as X9.63 has it.
  let open: Data
  /// What the app keeps of the other half. Only this phone can use it, so it can
  /// stand in a file.
  let sealed: Data
  let sign: @Sendable (Data) throws -> Data

  /// Makes a new one, after this phone has looked at the face of the person, or
  /// has taken their finger or their code. With the code, the person sees the
  /// reason. A phone without a code cannot have such a key.
  @concurrent
  static func make(for reason: String) async throws -> PhoneKey {
    let (person, rule) = try await look(for: reason)
    return PhoneKey(
      try SecureEnclave.P256.Signing.PrivateKey(accessControl: rule, authenticationContext: person))
  }

  /// Takes the one that the app has kept, after the same look. It signs without
  /// another one until the app lets go of it.
  @concurrent
  static func take(_ sealed: Data, for reason: String) async throws -> PhoneKey {
    let (person, _) = try await look(for: reason)
    return PhoneKey(
      try SecureEnclave.P256.Signing.PrivateKey(
        dataRepresentation: sealed, authenticationContext: person))
  }

  @concurrent
  private static func look(for reason: String) async throws -> (LAContext, SecAccessControl) {
    var why: Unmanaged<CFError>?
    guard
      let rule = SecAccessControlCreateWithFlags(
        nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, [.privateKeyUsage, .userPresence],
        &why)
    else { throw why?.takeRetainedValue() ?? LAError(.invalidContext) }
    let person = LAContext()
    _ = try await person.evaluateAccessControl(
      rule, operation: .useKeySign, localizedReason: reason)
    return (person, rule)
  }
}

extension PhoneKey {
  private init(_ key: SecureEnclave.P256.Signing.PrivateKey) {
    self.init(open: key.publicKey.x963Representation, sealed: key.dataRepresentation) {
      try key.signature(for: $0).derRepresentation
    }
  }
}

extension LAError {
  /// The person does not want it after all, or is not the right one.
  var isNo: Bool {
    [.userCancel, .systemCancel, .appCancel, .authenticationFailed].contains(code)
  }
}

/// What a phone sends to the house whose trust it wants. Orac puts the same words
/// together, and compares (`Orac.Phones.Signed`).
struct TrustRequest: Encodable, Equatable {
  let house: House.ID
  let key: String
  /// The id that this phone had there before.
  let was: String?
  /// It shows that the phone knows the code, and that nobody has put another key in
  /// the place of this one.
  let proof: String
  let signature: String

  init(house: House.ID, code: String, was: String?, key: PhoneKey) throws {
    let open = key.open.base64EncodedString()
    let words = Data(["orac trust 1", house, open, was ?? ""].joined(separator: "\n").utf8)
    let proof = HMAC<SHA256>.authenticationCode(
      for: words, using: SymmetricKey(data: Data(code.utf8)))
    (self.house, self.key, self.was) = (house, open, was)
    self.proof = Data(proof).base64EncodedString()
    signature = try key.sign(words).base64EncodedString()
  }
}

/// An order with the signature of this phone. Orac puts the same words together here
/// too.
struct SignedOrder: Encodable {
  let house: House.ID
  let number: String
  /// What the order brings, eg the offer for a picture.
  let with: String?
  let signature: String

  init(_ order: Order, in house: House.ID, with: String? = nil, key: PhoneKey) throws {
    let more = with.map { Data(SHA256.hash(data: Data($0.utf8))).base64EncodedString() }
    let words = ["orac order 1", house, order.number, order.order, more ?? "", order.name]
    (self.house, number, self.with) = (house, order.number, with)
    signature = try key.sign(Data(words.joined(separator: "\n").utf8)).base64EncodedString()
  }
}
