import LocalAuthentication
import OSLog

/// A person looks through a camera. The app draws that page by itself, over the pages
/// of the house. So no page can change the name on it, which is the one that the
/// phone signs.
///
/// The camera shows its picture as long as the page is there. When it stops, the app
/// asks for it again and again.
@MainActor @Observable
final class Camera {
  enum Trouble: Error {
    case notTrusted
    case noAnswer
    /// The camera has answered, but nothing moves.
    case noPicture

    @MainActor var words: String {
      switch self {
      // The two last words stay on one line.
      case .notTrusted: "This \(Trust.device) is not\u{a0}trusted."
      case .noAnswer: "Not answering."
      case .noPicture: "No picture."
      }
    }
  }

  struct Patience {
    /// After this, the person reads what is wrong. Nobody shall take an old picture
    /// for the present, so one that stands still for this long goes.
    var forPicture = Duration.seconds(10)
    var betweenTries = Duration.seconds(2)
  }

  /// What the house calls the camera, and its room.
  private(set) var name: String?
  private(set) var room: String?
  /// It says that this is a camera, eg `Front Door camera`.
  var title: String? {
    name.map { $0.localizedCaseInsensitiveContains("camera") ? $0 : "\($0) camera" }
  }
  /// The phone has not looked at the face of the person yet.
  private(set) var isLocked: Bool
  private(set) var trouble: Trouble?
  /// Each try has one of its own.
  private(set) var picture: LivePicture? { didSet { oldValue?.end() } }
  private(set) var isLive = false
  /// Whether somebody hears of it when something moves there. It is `nil` as long as
  /// the house has not said it, and some cameras have no such alert.
  private(set) var alert: Key.State? {
    didSet { if alert == .on || alert == .off { wasOn = alert == .on } }
  }
  /// Something else is in front of the app, eg the list of the open apps. It shall
  /// not show the picture.
  var isCovered = false

  /// The person goes back, or does not want to show their face.
  @ObservationIgnored var leave: () -> Void = {}

  /// The path of its file, eg `home/porch/front-door`.
  @ObservationIgnored private let id: String
  @ObservationIgnored private let house: House
  @ObservationIgnored private let trust: Houses.Trust?
  @ObservationIgnored private let patience: Patience
  @ObservationIgnored private let takeKey: @Sendable (Data, String) async throws -> PhoneKey
  @ObservationIgnored private let makePicture: @MainActor () -> LivePicture
  /// One look at the face is enough as long as the page is there.
  @ObservationIgnored private var key: PhoneKey?
  /// What the house has said last about the alert. When a push comes to nothing, the
  /// next one wants the same again.
  @ObservationIgnored private var wasOn = false
  @ObservationIgnored private var looking: Task<Void, any Error>?
  @ObservationIgnored private var waiting: Task<Void, any Error>?

  init(
    _ id: String, in house: House, trust: Houses.Trust?, patience: Patience = Patience(),
    takeKey: @escaping @Sendable (Data, String) async throws -> PhoneKey = PhoneKey.take,
    makePicture: @escaping @MainActor () -> LivePicture = { LivePicture() }
  ) {
    (self.id, self.house, self.trust, self.patience) = (id, house, trust, patience)
    (self.takeKey, self.makePicture) = (takeKey, makePicture)
    isLocked = trust != nil
  }

  func begin() {
    looking?.cancel()
    picture = nil
    looking = Task { [weak self, patience] in
      while self != nil {
        try await self?.look()
        try await Task.sleep(for: patience.betweenTries)
      }
    }
  }

  func end() {
    looking?.cancel()
    waiting?.cancel()
    (picture, key) = (nil, nil)
  }

  /// Shows one picture until it ends, and says why it has ended. It throws when it
  /// makes no sense to try again.
  private func look() async throws {
    do { try await see() } catch {
      try Task.checkCancellation()
      picture = nil
      switch error {
      case let no as LAError where no.isNo:
        leave()
        throw no
      case Trouble.notTrusted:
        show(.notTrusted)
        alert = nil
        throw error
      case is TooLate: break
      case Trouble.noAnswer: show(.noAnswer)
      case _:
        // Nobody was there, or this phone could not make the offer or the signature.
        Logger().error("No picture of a camera: \(error.forTheLog, privacy: .public)")
        show(.noAnswer)
      }
    }
  }

  private func see() async throws {
    let order = try await order("look")
    let picture = makePicture()
    picture.moves = { [weak self] in self?.moves() }
    self.picture = picture
    // The phone makes its offer while it looks at the face.
    let offer = Task { try await picture.offer(with: order.channel) }
    let key = try await openKey()
    let signed = try SignedOrder(order, in: house.id, with: try await offer.value, key: key)
    expect(.noAnswer)
    for try await line in try await Door.lines(after: signed, in: house) {
      try hear(line, for: picture)
    }
    throw Trouble.noAnswer
  }

  /// The number of the order was too old, eg because the person took their time for
  /// the look at their face.
  private struct TooLate: Error {}

  /// What the app itself reads in a line of the house. The rest is for the picture.
  private struct Line: Decodable {
    let alert: String?
    let answer: String?
    let error: String?

    /// It is `nil` for an empty line, and it throws when Orac says no.
    init?(_ line: String) throws {
      guard let said = try? JSONDecoder().decode(Self.self, from: Data(line.utf8)) else {
        return nil
      }
      switch said.error {
      case nil: self = said
      case "number": throw TooLate()
      case "phone", "signature": throw Trouble.notTrusted
      case _: throw Trouble.noAnswer
      }
    }
  }

  private func hear(_ line: String, for picture: LivePicture) throws {
    guard let said = try Line(line) else { return }
    if let alert = said.alert.flatMap(Key.State.init) { self.alert = alert }
    if said.answer != nil { expect(.noPicture) }
    picture.hear(line)
  }

  private func moves() {
    (isLive, trouble) = (true, nil)
    expect(.noPicture)
  }

  /// This is what is wrong when nothing moves for a while.
  private func expect(_ trouble: Trouble) {
    waiting?.cancel()
    waiting = .later(patience.forPicture) { [weak self] in
      self?.show(trouble)
      // The camera can still answer, but this one has done so already.
      if trouble == .noPicture { self?.begin() }
    }
  }

  private func show(_ trouble: Trouble) {
    waiting?.cancel()
    (isLive, self.trouble) = (false, trouble)
  }

  /// Orac writes the order down, and the app takes only the one that the person
  /// wants.
  private func order(_ verb: String, _ turn: Key.Turn? = nil) async throws -> Order {
    let said = await Door.order(for: id, turn, by: trust?.phone, in: house)
    try Task.checkCancellation()
    switch said {
    case .order(let order) where order.order == "\(verb) \(id)":
      (name, room) = (order.name, order.room)
      return order
    case .stranger(let name, let room):
      (self.name, self.room) = (name, room)
      throw Trouble.notTrusted
    case _: throw Trouble.noAnswer
    }
  }

  /// The phone looks at the face of the person for it, once.
  private func openKey() async throws -> PhoneKey {
    if let key { return key }
    guard let trust, let title else { throw Trouble.notTrusted }
    trouble = nil
    let key: PhoneKey
    do { key = try await takeKey(trust.key, title) } catch let no as LAError where no.isNo {
      throw no
    } catch {
      Logger().error("This device cannot use its key for a house: \(error, privacy: .public)")
      throw Trouble.notTrusted
    }
    // The person can have left the page in the meantime.
    try Task.checkCancellation()
    (self.key, isLocked) = (key, false)
    return key
  }

  /// The person has pushed the key of the alert.
  func pushAlert() {
    guard let key, alert != nil, alert != .changing else { return }
    alert = .changing
    Task {
      do { alert = try await turnAlert(wasOn ? .off : .on, with: key) } catch {
        Logger().error("The alert of a camera: \(error.forTheLog, privacy: .public)")
        // The house can have said in the meantime how it is.
        if alert == .changing { alert = .failed }
      }
    }
  }

  private func turnAlert(_ turn: Key.Turn, with key: PhoneKey) async throws -> Key.State {
    let order = try await order("alert-\(turn.rawValue)", turn)
    let signed = try SignedOrder(order, in: house.id, key: key)
    for try await line in try await Door.lines(after: signed, in: house) {
      if let now = try Line(line)?.alert.flatMap(Key.State.init) { return now }
    }
    throw Trouble.noAnswer
  }
}
