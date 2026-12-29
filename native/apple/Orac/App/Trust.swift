import LocalAuthentication
import OSLog
import SwiftUI

/// How this phone gets onto the list of the phones that a house trusts. It begins
/// with the link in the QR code on Orac's page. First the app looks for that house,
/// then it asks the person, and then the phone looks at their face.
@MainActor @Observable
final class Trust {
  enum Trouble {
    case noAnswer
    /// Without one, a phone cannot have a key that waits for a person.
    case noPasscode
    /// The code is too old, or somebody has closed its card.
    case code
    /// Another phone was faster. An administrator can remove that one.
    case used
    /// Orac cannot write the phone down, eg because its disk is full.
    case kept
    case other

    @MainActor var words: String {
      switch self {
      case .noAnswer: "Orac does not answer."
      case .noPasscode: "Set a passcode for this \(Trust.device) first."
      case .code: "This code does not work any more. Make a new one."
      case .used:
        "Another phone has used this code. Remove that phone from the list in Orac, and make a new code."
      case .kept: "Orac cannot write that down now."
      case .other: "That did not work. Try again."
      }
    }
  }

  struct Patience {
    /// How long the app looks for the house.
    var forHouse = Duration.seconds(5)
    var betweenRounds = Duration.milliseconds(500)
  }

  static let device = {
    #if os(iOS)
      UIDevice.current.localizedModel
    #else
      "Mac"
    #endif
  }()

  /// The house that wants an answer of the person. It stays while its question goes
  /// off the screen.
  private(set) var house: House?
  var isAsking = false
  var trouble: Trouble?

  /// The app looks for the house of a link.
  private(set) var isLooking = false

  /// The houses that have answered the app just now, eg on the home network.
  @ObservationIgnored var found: () -> [House] = { [] }
  /// The app begins to look for a house, or has ended it.
  @ObservationIgnored var changed: () -> Void = {}
  /// This house trusts the phone now.
  @ObservationIgnored var open: (House) -> Void = { _ in }
  /// No question is on the screen, and none still goes off it.
  @ObservationIgnored var isScreenFree: () -> Bool = { true }

  @ObservationIgnored private let houses: Houses
  @ObservationIgnored private let patience: Patience
  @ObservationIgnored private let makeKey: @Sendable (String) async throws -> PhoneKey
  @ObservationIgnored private var link: TrustLink?
  @ObservationIgnored private var looking: Task<Void, any Error>?

  init(
    houses: Houses, patience: Patience = Patience(),
    makeKey: @escaping @Sendable (String) async throws -> PhoneKey = PhoneKey.make
  ) {
    (self.houses, self.patience, self.makeKey) = (houses, patience, makeKey)
  }

  /// A person has opened such a link, eg with the camera.
  func follow(_ link: TrustLink) {
    (self.link, isLooking, isAsking, trouble) = (link, true, false, nil)
    look()
    changed()
  }

  /// Something is in front of the app, eg Apple's question about the home network.
  /// Until the person has answered that, no house can answer the app.
  func pause() { looking?.cancel() }

  func wake() { if isLooking { look() } }

  private func look() {
    looking?.cancel()
    looking = Task { [weak self, patience] in
      let end = ContinuousClock.now + patience.forHouse
      repeat {
        guard let self, let link else { return }
        let there = await find(link)
        try Task.checkCancellation()
        if let there {
          try await untilScreenIsFree()
          return ask(there)
        }
        try await Task.sleep(for: patience.betweenRounds)
      } while ContinuousClock.now < end
      self?.stop(with: .noAnswer)
    }
  }

  /// The app asks a house that it knows at its own address. So no link can lead a
  /// person to another place with the name of their house.
  private func find(_ link: TrustLink) async -> House? {
    let isIt = { (house: House) in house.id == link.house }
    let address = houses.all.first(where: isIt)?.address ?? link.address
    if let address, let there = await Door.look(for: link.house, at: address, by: Door.calm) {
      return there.house
    }
    // It can have a new address by now, and a link can have none.
    return found().first(where: isIt)
  }

  /// A person can scan a second code while the app still asks about the first one. When
  /// the new question comes before the last one has left the screen, its buttons do
  /// nothing, or iOS does not show it at all.
  private func untilScreenIsFree() async throws {
    while !isScreenFree() { try await Task.sleep(for: .milliseconds(50)) }
  }

  private func ask(_ house: House) {
    (isLooking, self.house, isAsking) = (false, house, true)
    changed()
  }

  private func stop(with trouble: Trouble) {
    (isLooking, link, self.trouble) = (false, nil, trouble)
    changed()
  }

  @discardableResult
  func answer(_ yes: Bool) -> Task<Void, Never>? {
    guard let house, let link else { return nil }
    (isAsking, self.link) = (false, nil)
    return yes ? Task { trouble = await trust(house, link.code) } : nil
  }

  private func trust(_ house: House, _ code: String) async -> Trouble? {
    do {
      let key = try await makeKey("Trust this \(Self.device)")
      let request = try TrustRequest(
        house: house.id, code: code, was: houses.trust(of: house.id)?.phone, key: key)
      // The answer can get lost on the Wi-Fi. The same phone gets it once more.
      var answer = await Door.trust(request, in: house)
      if answer == nil { answer = await Door.trust(request, in: house) }
      switch answer {
      case .phone(let id):
        houses.keep(.init(phone: id, key: key.sealed), of: house)
        open(house)
        return nil
      case .no(let why): return Self.troubles[why] ?? .other
      case nil: return .noAnswer
      }
    } catch let no as LAError where no.code == .passcodeNotSet {
      return .noPasscode
    } catch let no as LAError where no.isNo {
      return nil
    } catch {
      Logger().error("This device has made no key for a house: \(error, privacy: .public)")
      return .other
    }
  }

  /// The words of `/app/trust` (`OracWeb.AppController`).
  private static let troubles: [String: Trouble] = ["code": .code, "used": .used, "kept": .kept]
}
