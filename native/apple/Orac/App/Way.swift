import Observation

/// The way to the house, in one window. It opens the house that a person used
/// last. While no page is there, it looks for the house, and for another one.
///
/// It decides, and the others do it: `Pages` has the page, `Camera` the picture of a
/// camera, `House.round` asks the addresses, and `HouseView` draws what `silence` says
/// while no page is there. The window calls `wake`, `pause` and `sleep`, so the app looks
/// for a house only while a person can see it. And a house opens with no push only while
/// the window has no page (`opensByItself`).
@MainActor @Observable
final class Way {
  struct Patience {
    /// On the first start, the app looks for this long before it says so.
    var beforeWords = Duration.seconds(1)
    /// And after this long, it also shows the field for an address.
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
  let trust: Trust
  /// The person looks through it. Its page lies over those of the house.
  private(set) var camera: Camera?
  /// The house in this window. It is `nil` before the first one, and while an
  /// address that a person has typed gives no answer.
  private(set) var house: House?
  /// The houses that have answered just now.
  private(set) var found: [House] = []
  /// The person wants to see the list of the houses.
  private(set) var isChoosing = false

  private var needsWords = false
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
  @ObservationIgnored private var looking: Task<Void, any Error>?
  @ObservationIgnored private var asking: Task<Void, any Error>?
  @ObservationIgnored private var arriving: Task<Void, any Error>?
  @ObservationIgnored private var waiting: [Task<Void, any Error>] = []

  init(
    pages: Pages = Pages(), houses: Houses = .shared, questions: Questions = .shared,
    trust: Trust? = nil, nearby: any Nearby = HomeNetwork(),
    ports: [Int] = Array(Address.ports), patience: Patience = Patience()
  ) {
    (self.pages, self.houses, self.questions, self.nearby) = (pages, houses, questions, nearby)
    (self.ports, self.patience) = (ports, patience)
    self.trust = trust ?? Trust(houses: houses)
    pages.changed = { [weak self] in self?.pagesChanged() }
    pages.showHouses = { [weak self] in self?.showList() }
    pages.hasMoreHouses = { houses.all.count > 1 }
    pages.follow = { [trust = self.trust] in trust.follow($0) }
    pages.showCamera = { [weak self] in self?.show(camera: $0, in: $1) }
    houses.whenChanged.append { [weak self] in self?.leave($0) }
    self.trust.found = { [weak self] in self?.found ?? [] }
    self.trust.changed = { [weak self] in self?.look() }
    self.trust.open = { [weak self] in self?.choose($0) }
  }

  /// A person looks at the app, for the first time or again.
  func wake() {
    // The question for their face covers the app for a moment. Who looks through a
    // camera has not come from somewhere else.
    (isAwake, isArriving) = (true, camera == nil)
    if pages.stage == .nowhere, let last = houses.all.first { open(last) }
    pages.wake()
    arrive()
    waitForWords()
    // Maybe the person has just let the app use the network, and then it looks
    // anew. Else a search goes on, because an answer can take some seconds.
    if !isAllowed { stopLooking() }
    trust.wake()
    camera?.isCovered = false
    look()
    askPage()
  }

  /// Something else is in front of the app, eg Apple's question about the
  /// network. So nobody waits for the words and the field now.
  func pause() {
    for task in waiting { task.cancel() }
    trust.pause()
    camera?.isCovered = true
  }

  /// The app is away, or its window has gone.
  func sleep() {
    isAwake = false
    pause()
    leaveCamera()
    pages.talk.end()
    look()
  }

  func showList() {
    isChoosing = true
    leaveCamera()
    look()
  }

  /// A second push on the tile, before the page is there, does nothing.
  private func show(camera id: String, in house: House) {
    guard camera == nil else { return }
    let camera = Camera(id, in: house, trust: houses.trust(of: house.id))
    camera.leave = { [weak self] in self?.leaveCamera() }
    (self.camera, isArriving) = (camera, false)
    camera.begin()
  }

  private func leaveCamera() {
    camera?.end()
    camera = nil
  }

  /// The person has pushed the name of a house.
  func choose(_ house: House) {
    (isChoosing, isArriving) = (false, false)
    leaveCamera()
    if house.id == self.house?.id, pages.stage == .open { return look() }
    open(found.first { $0.id == house.id } ?? house)
  }

  /// The person has typed an address.
  func open(typed: String) {
    (isChoosing, isArriving) = (false, false)
    house = nil
    pages.open(oneOf: Address.all(typed: typed))
  }

  /// A push outside the pages needs a yes first, eg on the Lock Screen. So its
  /// house opens, and the page asks.
  func askPage() {
    guard isAwake, pages.isInFront, let question = questions.give(to: self) else { return }
    guard question.until > .now,
      let house = houses.all.first(where: { $0.id == question.key.house })
    else { return questions.forget(question) }
    if isChoosing || house.id != self.house?.id { choose(house) }
    guard pages.stage == .open, pages.house?.id == house.id else { return }
    leaveCamera()
    var push = ["id": question.key.path]
    push["turn"] = question.turn?.rawValue
    pages.tell(.ask, push) { [questions] in questions.forget(question) }
  }

  /// These houses are not on the list any more, maybe because of another window. A person
  /// has forgotten one, or a new Orac has taken its place, and then this window goes on
  /// with that. An open page of the old one would bring it back.
  private func leave(_ gone: Set<House.ID>) {
    if let house, gone.contains(house.id) {
      leaveCamera()
      if let new = houses.all.first(where: { $0.takesPlace(of: house) }) {
        open(new)
      } else {
        (self.house, isChoosing) = (nil, true)
        pages.close()
      }
    }
    pages.tellWhatItTakes()
    gone.forEach(pages.forget)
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

  private func waitForWords() {
    pause()
    waiting = [
      .later(patience.beforeWords) { [weak self] in self?.needsWords = true },
      .later(patience.beforeField) { [weak self] in self?.needsField = true },
    ]
  }
}

// MARK: The search

extension Way {
  /// Looks for houses as long as a person needs one, and no longer.
  private func look() {
    let isNeeded = isAwake && (isChoosing || trust.isLooking || needsPage)
    guard isNeeded == (looking == nil) else { return }
    if isNeeded {
      looking = Task { [weak self, nearby, patience] in
        while true {
          for await sight in nearby.look() where !Task.isCancelled { self?.saw(sight) }
          // The system can end a search. Then another one begins.
          try await Task.sleep(for: patience.betweenRounds)
        }
      }
      ask()
    } else {
      stopLooking()
      asking?.cancel()
      (computers, found, isClosed) = ([], [], false)
    }
  }

  private func stopLooking() {
    looking?.cancel()
    looking = nil
  }

  /// The window has no page, and none is on its way.
  private var needsPage: Bool { pages.stage == .nowhere || pages.stage.isSilent }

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
    if let house = opensByItself { open(house) }
  }

  /// The house that has answered and that opens with no push. A person who has chosen a
  /// house or an address stays there. And nobody gets another house while they use this
  /// one, eg while Orac starts again, or while the app looks for the house of a link.
  private var opensByItself: House? {
    if isChoosing || !needsPage { return nil }
    guard let house else { return pages.stage == .nowhere && found.count == 1 ? found[0] : nil }
    guard let same = found.first(where: { $0.id == house.id }) else {
      return isArriving ? mine.first : nil
    }
    // At its old address, the page comes by itself.
    return same.address == house.address ? nil : same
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
    case .nowhere: return needsField || strangers.count > 1 ? .which(reason) : start
    case .opening:
      if house == nil { return .which(search) }
      return houses.all.isEmpty ? start : .nothing
    case .away, .reconnecting:
      guard let house else { return .which(.noAnswer) }
      // Before the first page of a house, nothing was ever connected.
      guard hasOpened(house) else { return start }
      return pages.stage == .away ? .nothing : .reconnecting
    case .down: return house == nil ? .which(.noAnswer) : .down
    }
  }

  /// The person has opened something of the app itself over the page. While the house is
  /// silent, the page keeps the keyboard, so a person who writes there can go on.
  var coversPage: Bool { isChoosing || camera != nil }

  /// After a No to Apple's question, the app cannot look. It says that a bit later,
  /// with the field.
  private var start: Silence { needsWords && isAllowed ? .looking : .starting }

  private var reason: Silence.Reason? {
    if !isAllowed { return .notAllowed }
    return isClosed ? .closed : search
  }

  /// With the name of a house on the screen, nobody has to know that the app looks.
  private var search: Silence.Reason? {
    houses.all.isEmpty && strangers.isEmpty ? .notFound : nil
  }
}
