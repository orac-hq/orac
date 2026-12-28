import CryptoKit
import Observation
import WebKit

/// The pages of a house in one window, as Orac serves them. So a new panel is in the app
/// at the same moment as in a browser.
///
/// `Way` opens a house here and closes it, and `HouseView` draws the `view`. This class
/// says in which `Stage` the page is, asks a silent house again and again, and carries the
/// words between the page and the app (`FromPage` and `FromApp`). A page is open only when
/// it has said `ready`. That it has loaded proves nothing: it can be there and have lost
/// Orac.
///
/// On another network, another computer can have the address of this house. So the app asks
/// before each page which house answers there. Each house has a view and a store of its own,
/// so that nothing of one comes to another. And the page can say that a person has pushed
/// something, but the app does not go by that: it opens the microphone and the page of a
/// camera only right after a push that it has seen itself.
@MainActor @Observable
final class Pages: NSObject {
  enum Stage {
    /// Nobody has said yet where the house is.
    case nowhere
    /// The app has asked for the page a moment ago.
    case opening
    case open
    /// The house has just gone silent. The app asks it again and again, and most gaps are
    /// over before a person can read a word.
    case away
    /// It is still silent, and the app says so.
    case reconnecting
    /// The house is silent for longer. The app still goes on asking.
    case down

    var isSilent: Bool { [.away, .reconnecting, .down].contains(self) }
  }

  struct Patience {
    /// A page that comes within this time needs no words. One that has begun to
    /// come gets the same time once more.
    var beforeWords = Duration.seconds(1)
    /// How long a house is silent before the app says that it is reconnecting.
    var beforeReconnecting = Duration.milliseconds(300)
    /// How long a house is silent before the connection is down.
    var beforeDown = Duration.seconds(3)
    /// After this, it asks again for a page that does not come. A page that has
    /// begun to come gets the same time once more.
    var forAnswer = Duration.seconds(10)
    /// How long it waits after a No.
    var afterNo = Duration.seconds(1)
    /// The microphone starts only this soon after a push, and the page of a camera
    /// opens only then. A push on the microphone of another page opens the chat first.
    var afterPush = Duration.seconds(5)
  }

  /// In a smaller window, a remote with many keys would have no room for them.
  static let smallest = CGSize(width: 320, height: 375)

  private(set) var stage = Stage.nowhere
  /// Where the house is. It is `nil` while no house has answered at an address that a
  /// person has typed.
  var address: Address? { id == nil ? nil : places.first }
  /// The house that the page is of, as the page itself says it. It counts only
  /// while the page is open.
  private(set) var house: House?
  let talk: Talk
  /// Each house has its own.
  var view: WebView {
    access(keyPath: \.view)
    let view = shown ?? makeView()
    shown = view
    return view
  }
  @ObservationIgnored private var shown: WebView?
  /// The house that has to answer at the address. Nobody knows it yet when a person
  /// has typed the address.
  @ObservationIgnored private var id: House.ID?
  /// Its address, or all that a person can mean with the one that they have typed.
  @ObservationIgnored private var places: [Address] = []

  /// Hears of each new stage, and of each page that is there.
  @ObservationIgnored var changed: () -> Void = {}
  /// The person has pushed the name of the house.
  @ObservationIgnored var showHouses: () -> Void = {}
  /// The person has pushed the link of a QR code, on the page of the trusted phones.
  @ObservationIgnored var follow: (TrustLink) -> Void = { _ in }
  /// The person has pushed the tile of a camera. The page says which one it is.
  @ObservationIgnored var showCamera: (String, House) -> Void = { _, _ in }
  @ObservationIgnored var hasMoreHouses: () -> Bool = { false }

  @ObservationIgnored private let patience: Patience
  @ObservationIgnored private let line: URLSession
  @ObservationIgnored private let store: @MainActor (House.ID) -> WKWebsiteDataStore
  @ObservationIgnored private let openInBrowser: @MainActor (URL) -> Void
  /// The page that a person saw last. It comes back when the system has ended it.
  @ObservationIgnored private var last: URL?
  @ObservationIgnored private var mustClose = false
  /// The page that the app has asked for, until it begins to come.
  @ObservationIgnored private var asked: WKNavigation?
  /// When a person pushed something on the page, as the app itself has seen it.
  @ObservationIgnored private var pushed: ContinuousClock.Instant?
  @ObservationIgnored private var watching: NSKeyValueObservation?
  /// It is `nil` while a page is there. One that has lost Orac asks by itself.
  @ObservationIgnored private var asking: Task<Void, any Error>?
  @ObservationIgnored private var waiting: Task<Void, any Error>?
  #if os(iOS)
    @ObservationIgnored private var hand: UIImpactFeedbackGenerator?
  #endif

  init(
    patience: Patience = Patience(),
    talk: Talk = Talk(),
    line: URLSession = Door.calm,
    store: @escaping @MainActor (House.ID) -> WKWebsiteDataStore = WKWebsiteDataStore.of,
    openInBrowser: @escaping @MainActor (URL) -> Void = Pages.openInBrowser
  ) {
    (self.patience, self.talk, self.line) = (patience, talk, line)
    (self.store, self.openInBrowser) = (store, openInBrowser)
    super.init()
    talk.tell = { [weak self] words, listens in
      self?.tell(.heard, ["words": words, "listens": listens])
    }
    talk.leave = { [weak self] in _ = self?.view.goBack() }
    talk.close = { [weak self] in self?.closeChat() }
  }

  /// Shows the pages of this house. Without an address, nothing can answer. When a
  /// person has typed the address, the house that answers there counts.
  func open(_ address: Address?, of house: House.ID? = nil) {
    open(oneOf: [address].compactMap { $0 }, of: house)
  }

  /// A person can mean more than one address with what they type (`Address.all`).
  func open(oneOf places: [Address], of house: House.ID? = nil) {
    belong(to: house)
    self.places = places
    last = places.first?.url
    move(to: .opening)
    ask()
  }

  /// Leaves the house.
  func close() {
    askNoMore()
    belong(to: nil)
    (places, last, asked) = ([], nil, nil)
    move(to: .nowhere)
  }

  /// The page of the house before ends with its view, and so does all that only
  /// this window knows of that house, eg which chat was open.
  private func belong(to house: House.ID?) {
    guard house != id else { return }
    (id, pushed) = (house, nil)
    shown?.stopLoading()
    shown?.navigationDelegate = nil
    withMutation(keyPath: \.view) { shown = nil }
  }

  /// Takes away all that the pages of this house have kept.
  func forget(_ house: House.ID) {
    Task { [store = store(house)] in
      await store.removeData(
        ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }
  }

  /// A person looks at the app again. So it asks a silent house at once, and its
  /// words begin from the start.
  func wake() {
    guard stage.isSilent else { return }
    move(to: .away)
    if asking != nil { ask() }
  }

  /// On a Mac, a person can see a window that they do not use.
  var isInFront: Bool {
    #if os(iOS)
      true
    #else
      view.window == nil || view.window == MacApp.inFront
    #endif
  }

  /// The page hears the keys of a keyboard, eg the arrows, before anybody has
  /// touched it.
  func takeKeyboard() {
    #if os(iOS)
      view.becomeFirstResponder()
    #else
      view.window?.makeFirstResponder(view)
    #endif
  }

  /// Something of the app itself lies over the page. So the page hears no key.
  func giveKeyboardBack() {
    #if os(iOS)
      view.endEditing(true)
      view.resignFirstResponder()
    #else
      view.window?.makeFirstResponder(nil)
    #endif
  }

  /// The page shows only the keys that this app takes on this device.
  func tellWhatItTakes() { Task { tell(.can, ["words": await known]) } }

  /// It fails only when the page has just gone. `heard` hears if the page has the
  /// word.
  func tell(
    _ word: FromApp, _ detail: [String: Any] = [:], heard: @escaping @MainActor () -> Void = {}
  ) {
    guard stage == .open else { return }
    view.callAsyncJavaScript(
      "window.dispatchEvent(new CustomEvent(word, {detail}))",
      arguments: ["word": "orac:\(word.rawValue)", "detail": detail], in: nil, in: .page
    ) { if case .success = $0 { heard() } }
  }

  /// Asks for the page until it says that it is there.
  private func ask() {
    guard let last else { return silent() }
    ask(after: patience.forAnswer)
    if id != nil {
      asked = view.load(URLRequest(url: last))
    } else {
      Task { [places] in
        let there = await Door.look(at: places, by: line)
        guard id == nil, places == self.places else { return }
        guard let house = there?.house else { return askLater() }
        belong(to: house.id)
        (self.places, self.last) = ([house.address], house.address.url)
        ask()
      }
    }
  }

  private func ask(after time: Duration) {
    asking?.cancel()
    asking = .later(time) { [weak self] in self?.ask() }
  }

  private func askNoMore() {
    asking?.cancel()
    asking = nil
  }

  private func askLater() {
    silent()
    ask(after: patience.afterNo)
  }

  private func silent() {
    if !stage.isSilent { move(to: .away) }
  }

  private func move(to stage: Stage) {
    self.stage = stage
    talk.stop()
    waiting?.cancel()
    switch stage {
    case .opening: waitForPage()
    case .away:
      wait(patience.beforeReconnecting) {
        $0.stage = .reconnecting
        $0.wait($0.patience.beforeDown - $0.patience.beforeReconnecting) { $0.stage = .down }
      }
    case .reconnecting: wait(patience.beforeDown) { $0.stage = .down }
    case .nowhere, .open, .down: break
    }
    changed()
  }

  /// A person has waited long enough by then to read a word at once.
  private func waitForPage() { wait(patience.beforeWords) { $0.move(to: .reconnecting) } }

  private func wait(_ time: Duration, then act: @escaping @MainActor (Pages) -> Void) {
    waiting?.cancel()
    waiting = .later(time) { [weak self] in if let self { act(self) } }
  }

  fileprivate func heard(_ message: WKScriptMessage) {
    guard
      let address, message.webView == shown,
      Origin(message.frameInfo.securityOrigin) == address.origin,
      let said = message.body as? [String: Any], let word = FromPage(said["word"])
    else { return }

    switch word {
    case .ready:
      // This page goes in a moment, because the app has asked for it again.
      guard asked == nil else { return }
      askNoMore()
      let about = House.About(said["house"])
      house = about?.id == id ? about.map { House(about: $0, address: address) } : nil
      if stage == .open { changed() } else { move(to: .open) }
      if mustClose { closeChat() }
      tellWhatItTakes()
      talk.learn()
    case .lost: if stage == .open { move(to: .away) }
    case .tick:
      #if os(iOS)
        hand?.impactOccurred()
        // So the next one comes as soon as the finger does.
        hand?.prepare()
      #endif
    case .chat: talk.open()
    case .listen:
      if hasJustPushed {
        talk.listen(for: said["names"] as? [String] ?? [])
      } else {
        tell(.heard, ["words": "", "listens": false])
      }
    case .stop: talk.stop()
    case .houses: showHouses()
    case .camera:
      if hasJustPushed, let house, let id = said["id"] as? String { showCamera(id, house) }
    }
  }

  fileprivate func sawPush() { pushed = .now }

  private var hasJustPushed: Bool { pushed.map { $0 + patience.afterPush > .now } ?? false }

  /// Only the page knows if its chat is open. One that has lost Orac hears this
  /// when it is back.
  private func closeChat() {
    mustClose = stage != .open
    tell(.leave)
  }

  #if os(macOS)
    // Nobody can trust a Mac yet.
    private static let hasCameras = false
  #else
    private static let hasCameras = true
  #endif

  private var known: [String] {
    get async {
      let canListen = await talk.ear.canListen
      return FromPage.allCases.filter { word in
        switch word {
        case .listen: canListen
        case .houses: hasMoreHouses()
        case .camera: Self.hasCameras
        default: true
        }
      }.map(\.rawValue)
    }
  }

  /// The name of an app that has a page for a camera (`OracWeb.AppCameras.shows?/1`).
  static let nameWithCameras = "Orac (camera)"

  private func makeView() -> WebView {
    let settings = WKWebViewConfiguration()
    settings.websiteDataStore = id.map(store) ?? .nonPersistent()
    let page = settings.userContentController
    page.add(Listener { [weak self] in self?.heard($0) }, name: "orac")
    page.add(Listener { [weak self] _ in self?.sawPush() }, contentWorld: .ofTheApp, name: "pushed")
    page.addUserScript(.tellsOfEachPush)
    // Orac draws a tile with a push for a camera only for an app that has a page for it.
    // It has to know that before the page is there.
    if Self.hasCameras {
      let usual = settings.applicationNameForUserAgent.map { $0 + " " } ?? ""
      settings.applicationNameForUserAgent = usual + Self.nameWithCameras
    }
    #if os(macOS)
      // Else Tab leads a person only from field to field, and to no key.
      settings.preferences.tabFocusesLinks = true
    #endif
    let view = WebView(frame: .zero, configuration: settings)
    view.navigationDelegate = self
    view.allowsLinkPreview = false
    view.underPageBackgroundColor = .ink
    #if DEBUG
      view.isInspectable = true
    #endif
    #if os(iOS)
      view.isOpaque = false
      view.backgroundColor = .ink
      view.scrollView.contentInsetAdjustmentBehavior = .never
      // Else iOS lays a shade over the top of the page, behind the clock.
      view.scrollView.topEdgeEffect.isHidden = true
      hand = UIImpactFeedbackGenerator(style: .light, view: view)
    #endif
    watching = view.observe(\.url) { [weak self] view, _ in
      MainActor.assumeIsolated { self?.moved(to: view.url) }
    }
    return view
  }

  private func moved(to url: URL?) {
    guard let url, Origin(url) == address?.origin else { return }
    last = url
  }

  nonisolated static func openInBrowser(_ url: URL) {
    Task { @MainActor in
      #if os(iOS)
        await UIApplication.shared.open(url)
      #else
        NSWorkspace.shared.open(url)
      #endif
    }
  }
}

extension Pages: WKNavigationDelegate {
  func webView(
    _ view: WKWebView, decidePolicyFor action: WKNavigationAction
  ) async -> WKNavigationActionPolicy {
    switch Lead(action, home: address?.origin) {
    case .page: return await houseAnswers(for: view) ? .allow : .cancel
    case .part: return .allow
    case .trust(let link): follow(link)
    case .browser(let url): openInBrowser(url)
    case .nowhere: break
    }
    return .cancel
  }

  /// In another network, another computer can have the address of the house. So the
  /// app asks before each page, and an open page asks before it connects again
  /// (`assets/js/link.js`). No cookie goes with the question, and it does not say
  /// which house has to answer. A house that does not answer is silent from now on.
  private func houseAnswers(for view: WKWebView) async -> Bool {
    guard let address, let id else { return false }
    let there = await Door.look(for: id, at: address, by: line)
    // The person can have gone to another house meanwhile.
    guard view == shown, address == self.address else { return false }
    if there == nil { askLater() }
    return there != nil
  }

  func webView(
    _: WKWebView, decidePolicyFor answer: WKNavigationResponse
  ) async -> WKNavigationResponsePolicy {
    guard let http = answer.response as? HTTPURLResponse, http.statusCode >= 400 else {
      return .allow
    }
    // The page can be gone for good, eg that of a device. The first page never is.
    last = address?.url
    askLater()
    return .cancel
  }

  func webView(_: WKWebView, didCommit page: WKNavigation?) {
    // The page that wanted to hear the person has gone.
    talk.stop()
    guard let page, page == asked else { return }
    asked = nil
    ask(after: patience.forAnswer)
    if stage == .opening { waitForPage() }
  }

  func webView(
    _: WKWebView, didFailProvisionalNavigation _: WKNavigation?, withError error: any Error
  ) { failed(error) }

  func webView(_: WKWebView, didFail _: WKNavigation?, withError error: any Error) {
    failed(error)
  }

  /// The page also fails when the app itself refuses a place, or ends a request
  /// to send the next one. Neither says anything about the house.
  private func failed(_ error: any Error) {
    if let error = error as? URLError, error.code != .cancelled { askLater() }
  }

  /// The system ends a page to save memory, most often while the app is away.
  func webViewWebContentProcessDidTerminate(_: WKWebView) {
    // A page that ends while it opens would end again at once.
    guard stage == .open else { return askLater() }
    move(to: .opening)
    ask()
  }
}

extension WKUserScript {
  /// The app itself sees each push of a person: a finger, the mouse, a key of a
  /// keyboard, and what VoiceOver does. A page cannot make one up, and it does not
  /// reach this script.
  fileprivate static let tellsOfEachPush = WKUserScript(
    source: """
      for (const push of ["click", "keydown"])
        addEventListener(push, ({isTrusted}) => {
          if (isTrusted) webkit.messageHandlers.pushed.postMessage(null)
        }, {capture: true})
      """,
    injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .ofTheApp)
}

extension WKContentWorld {
  fileprivate static let ofTheApp = WKContentWorld.world(name: "the app")
}

extension WKWebsiteDataStore {
  /// What the pages of one house keep, eg the order of its rooms and the sign-in for
  /// its files. Another house gets nothing of it, also not at the same address.
  static func of(_ house: House.ID) -> WKWebsiteDataStore {
    let hash = SHA256.hash(data: Data(house.utf8))
    return WKWebsiteDataStore(
      forIdentifier: UUID(uuid: hash.withUnsafeBytes { $0.loadUnaligned(as: uuid_t.self) }))
  }
}

extension Lead {
  @MainActor fileprivate init(_ action: WKNavigationAction, home: Origin?) {
    let cause: Cause =
      switch action.navigationType {
      case .linkActivated: .link
      case .formSubmitted: .form
      default: .itself
      }
    let frame = action.targetFrame.map { $0.isMainFrame ? Frame.whole : .part }
    self.init(to: action.request.url, by: cause, in: frame, home: home)
  }
}

extension Origin {
  @MainActor init?(_ page: WKSecurityOrigin) {
    self.init(scheme: page.protocol, host: page.host, port: page.port == 0 ? nil : page.port)
  }
}
