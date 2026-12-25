import Observation

/// The way to the house, in one window. It opens the house that a person used
/// last. While no page is there, it looks for the house, and for another one.
@MainActor @Observable
final class Way {
  struct Patience {
    /// On the first start, the app looks for this long before it shows the
    /// field for an address.
    var beforeField = Duration.seconds(3)
    /// The computers at home show themselves one after the other. So the app
    /// waits this long after the first house.
    var toSettle = Duration.milliseconds(500)
    /// The time from the last answers to the next questions.
    var betweenRounds = Duration.seconds(1)
    /// A person who has a page for this long has arrived.
    var toArrive = Duration.seconds(10)
  }

  let pages: Pages
  let houses: Houses
  let questions: Questions
  /// The house in this window. It is `nil` before the first one, and while an
  /// address that a person has typed gives no answer.
  private(set) var house: House?
  /// The houses that have answered just now.
  private(set) var found: [House] = []
  /// The person wants to see the list of the houses.
  private(set) var isChoosing = false

  private var needsField = false
  private var isAllowed = true
  /// A Home Assistant is there, but no Orac answers beside it.
  private var isClosed = false

  @ObservationIgnored private let nearby: any Nearby
  @ObservationIgnored private let ports: [Int]
  @ObservationIgnored private let patience: Patience
  @ObservationIgnored private var computers: [any Computer] = []
  @ObservationIgnored private var isAwake = true
  /// The person comes from somewhere else, maybe from another house of theirs.
  @ObservationIgnored private var isArriving = true
  @ObservationIgnored private var looking: Task<Void, Never>?
  @ObservationIgnored private var asking: Task<Void, any Error>?
  @ObservationIgnored private var arriving: Task<Void, any Error>?
  @ObservationIgnored private var waiting: Task<Void, any Error>?

  init(
    pages: Pages = Pages(), houses: Houses = .shared, questions: Questions = .shared,
    nearby: any Nearby = HomeNetwork(), ports: [Int] = Array(Address.ports),
    patience: Patience = Patience()
  ) {
    (self.pages, self.houses, self.questions, self.nearby) = (pages, houses, questions, nearby)
    (self.ports, self.patience) = (ports, patience)
    pages.changed = { [weak self] in self?.pagesChanged() }
    pages.showHouses = { [weak self] in self?.showList() }
    pages.hasMoreHouses = { houses.all.count > 1 }
    houses.whenForgotten.append { [weak self] in self?.leave($0) }
  }

  /// A person looks at the app, for the first time or again.
  func wake() {
    (isAwake, isArriving) = (true, true)
    if pages.stage == .nowhere, let last = houses.all.first { open(last) }
    pages.wake()
    arrive()
    waitForField()
    // Maybe the person has just answered Apple's question about the network.
    looking?.cancel()
    looking = nil
    look()
    askPage()
  }

  /// Something else is in front of the app, eg Apple's question about the
  /// network. So nobody waits for the field now.
  func pause() { waiting?.cancel() }

  /// The app is away, or its window has gone.
  func sleep() {
    isAwake = false
    pause()
    pages.talk.end()
    look()
  }

  func showList() {
    isChoosing = true
    look()
  }

  /// The person has pushed the name of a house.
  func choose(_ house: House) {
    (isChoosing, isArriving) = (false, false)
    if house.id == self.house?.id, pages.stage == .open { return look() }
    open(found.first { $0.id == house.id } ?? house)
  }

  /// The person has typed an address.
  func open(typed: String) {
    (isChoosing, isArriving) = (false, false)
    house = nil
    pages.open(Address(typed: typed))
  }

  /// A push outside the pages needs a yes first, eg on the Lock Screen. So its
  /// house opens, and the page asks.
  func askPage() {
    guard isAwake, pages.isInFront, let question = questions.waiting, questions.isFor(self)
    else { return }
    guard question.until > .now,
      let house = houses.all.first(where: { $0.id == question.key.house })
    else { return questions.forget(question) }
    if isChoosing || house.id != self.house?.id { choose(house) }
    guard pages.stage == .open, pages.house?.id == house.id else { return }
    var push = ["id": question.key.path]
    push["turn"] = question.turn?.rawValue
    pages.tell(.ask, push) { [questions] in questions.forget(question) }
  }

  /// A person has taken a house off the list, maybe in another window. An open page
  /// of it would bring it back.
  private func leave(_ forgotten: House.ID) {
    if forgotten == house?.id {
      (house, isChoosing) = (nil, true)
      pages.close()
    }
    pages.tellWhatItTakes()
    pages.forget(forgotten)
  }

  private func open(_ house: House) {
    self.house = house
    pages.open(house.address, of: house.id)
  }

  private func pagesChanged() {
    if pages.stage == .open, let now = pages.house {
      house = now
      houses.opened(now)
    }
    arrive()
    look()
    askPage()
  }

  private func arrive() {
    arriving?.cancel()
    guard pages.stage == .open else { return }
    arriving = .later(patience.toArrive) { [weak self] in self?.isArriving = false }
  }

  private func waitForField() {
    waiting?.cancel()
    waiting = .later(patience.beforeField) { [weak self] in self?.needsField = true }
  }
}

// MARK: The search

extension Way {
  /// Looks for houses as long as a person needs one, and no longer.
  private func look() {
    let isNeeded = isAwake && (isChoosing || pages.stage == .nowhere || pages.stage.isSilent)
    guard isNeeded == (looking == nil) else { return }
    if isNeeded {
      looking = Task { [weak self, nearby] in
        for await sight in nearby.look() { self?.saw(sight) }
      }
      ask()
    } else {
      looking?.cancel()
      asking?.cancel()
      (looking, computers, found, isClosed) = (nil, [], [], false)
    }
  }

  private func saw(_ sight: Sight) {
    switch sight {
    case .isAllowed(let isAllowed): self.isAllowed = isAllowed
    case .computers(let computers):
      self.computers = computers
      ask()
    }
  }

  private func ask() {
    asking?.cancel()
    asking = Task { [weak self, patience] in
      while true {
        await self?.askAll()
        try await Task.sleep(for: patience.betweenRounds)
      }
    }
  }

  /// Asks each address that the app knows, and each computer that it sees.
  private func askAll() async {
    let round = await House.round(
      at: houses.all.map(\.address), beside: computers, ports: ports, toSettle: patience.toSettle)
    guard !Task.isCancelled else { return }

    (found, isClosed) = round
    openByItself()
  }

  /// A person who has chosen a house or an address stays there. And nobody gets
  /// another house while they use this one, eg while Orac starts again.
  private func openByItself() {
    if isChoosing { return }
    if let house {
      if let same = found.first(where: { $0.id == house.id }) {
        // At its old address, the page comes by itself.
        if same.address != house.address { open(same) }
      } else if isArriving, let other = mine.first {
        open(other)
      }
    } else if pages.stage == .nowhere, found.count == 1 {
      open(found[0])
    }
  }
}

// MARK: What the app shows

extension Way {
  /// The houses that have answered and that the person has opened before.
  private var mine: [House] {
    houses.all.compactMap { known in found.first { $0.id == known.id } }
  }

  /// The houses that have answered and that the person has never opened.
  var strangers: [House] { found.filter { !hasOpened($0) } }

  private func hasOpened(_ house: House) -> Bool { houses.all.contains { $0.id == house.id } }

  /// What the app itself shows. It is `nil` while the page is there.
  var silence: Silence? {
    if isChoosing { return .which(reason) }
    switch pages.stage {
    case .open: return nil
    case .nowhere: return needsField || strangers.count > 1 ? .which(reason) : .looking
    case .opening:
      if house == nil { return .which(nil) }
      return houses.all.isEmpty ? .looking : .nothing
    case .reconnecting:
      guard let house else { return .which(.noAnswer) }
      // Before the first page of a house, nothing was ever connected.
      return hasOpened(house) ? .reconnecting : .looking
    case .down: return house == nil ? .which(.noAnswer) : .down
    }
  }

  private var reason: Silence.Reason? {
    if !isAllowed { return .notAllowed }
    return isClosed ? .closed : nil
  }
}
