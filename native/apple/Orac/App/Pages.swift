import Observation
import WebKit

/// The pages of a house, as Orac serves them. So a new panel is in the app at
/// the same moment as in a browser.
@MainActor @Observable
final class Pages: NSObject {
  enum Stage {
    /// Nobody has said yet where the house is.
    case nowhere
    /// The app has asked for the page a moment ago.
    case opening
    case open
    /// The house is silent. The app asks it again and again.
    case reconnecting
    /// The house is silent for longer. The app still goes on asking.
    case down

    var isSilent: Bool { self == .reconnecting || self == .down }
  }

  struct Patience {
    /// A page that comes within this time needs no words. One that has begun to
    /// come gets the same time once more.
    var beforeWords = Duration.seconds(1)
    /// How long the app is only reconnecting. After it, the connection is down.
    var beforeDown = Duration.seconds(3)
    /// After this, it asks again for a page that does not come. A page that has
    /// begun to come gets the same time once more.
    var forAnswer = Duration.seconds(10)
    /// How long it waits after a No.
    var afterNo = Duration.seconds(1)
  }

  /// In a smaller window, a remote with many keys would have no room for them.
  static let smallest = CGSize(width: 320, height: 375)

  private(set) var stage = Stage.nowhere
  private(set) var address: Address?
  /// The house that the page is of, as the page itself says it. It counts only
  /// while the page is open.
  private(set) var house: House?
  let talk: Talk
  /// It stays until a person forgets the house.
  var view: WebView {
    access(keyPath: \.view)
    return shown
  }
  @ObservationIgnored private lazy var shown = makeView()

  /// Hears of each new stage, and of each page that is there.
  @ObservationIgnored var changed: () -> Void = {}
  /// The person has pushed the name of the house.
  @ObservationIgnored var showHouses: () -> Void = {}
  @ObservationIgnored var hasMoreHouses: () -> Bool = { false }

  @ObservationIgnored private let patience: Patience
  @ObservationIgnored private let openInBrowser: @MainActor (URL) -> Void
  /// The page that a person saw last. It comes back when the system has ended it.
  @ObservationIgnored private var last: URL?
  /// The page that the app has asked for, until it begins to come.
  @ObservationIgnored private var asked: WKNavigation?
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
    openInBrowser: @escaping @MainActor (URL) -> Void = Pages.openInBrowser
  ) {
    self.patience = patience
    self.talk = talk
    self.openInBrowser = openInBrowser
    super.init()
    talk.tell = { [weak self] words, listens in
      self?.tell(.heard, ["words": words, "listens": listens])
    }
    talk.leave = { [weak self] in _ = self?.view.goBack() }
  }

  /// Shows the pages at this address. Without one, nothing can answer.
  func open(_ address: Address?) {
    self.address = address
    last = address?.url
    move(to: .opening)
    ask()
  }

  /// Leaves the house. Its page ends with the view, and so does all that only
  /// this window knows of the house, eg which chat was open.
  func close() {
    askNoMore()
    view.stopLoading()
    view.navigationDelegate = nil
    withMutation(keyPath: \.view) { shown = makeView() }
    (address, last, asked) = (nil, nil, nil)
    move(to: .nowhere)
  }

  /// Takes away what the pages of all other houses have kept.
  func keep(only houses: [House]) {
    Task { [store = view.configuration.websiteDataStore] in await store.keep(only: houses) }
  }

  /// A person looks at the app again. So it asks a silent house at once, and
  /// says from the start that it is reconnecting.
  func wake() {
    guard stage.isSilent else { return }
    move(to: .reconnecting)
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
    asked = view.load(URLRequest(url: last))
    ask(after: patience.forAnswer)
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
    if !stage.isSilent { move(to: .reconnecting) }
  }

  private func move(to stage: Stage) {
    self.stage = stage
    talk.stop()
    waiting?.cancel()
    switch stage {
    case .opening: waitForPage()
    case .reconnecting: wait(patience.beforeDown) { $0.stage = .down }
    case .nowhere, .open, .down: break
    }
    changed()
  }

  private func waitForPage() { wait(patience.beforeWords) { $0.silent() } }

  private func wait(_ time: Duration, then act: @escaping @MainActor (Pages) -> Void) {
    waiting?.cancel()
    waiting = .later(time) { [weak self] in if let self { act(self) } }
  }

  fileprivate func heard(_ message: WKScriptMessage) {
    guard
      let address, Origin(message.frameInfo.securityOrigin) == address.origin,
      let said = message.body as? [String: Any], let word = FromPage(said["word"])
    else { return }

    switch word {
    case .ready:
      // This page goes in a moment, because the app has asked for it again.
      guard asked == nil else { return }
      askNoMore()
      house = House.About(said["house"]).map { House(about: $0, address: address) }
      if stage == .open { changed() } else { move(to: .open) }
      tellWhatItTakes()
    case .lost: if stage == .open { move(to: .reconnecting) }
    case .tick:
      #if os(iOS)
        hand?.impactOccurred()
        // So the next one comes as soon as the finger does.
        hand?.prepare()
      #endif
    case .chat: talk.open()
    case .listen: talk.listen(for: said["names"] as? [String] ?? [])
    case .stop: talk.stop()
    case .houses: showHouses()
    }
  }

  private var known: [String] {
    get async {
      let canListen = await talk.ear.canListen
      return FromPage.allCases.filter { word in
        switch word {
        case .listen: canListen
        case .houses: hasMoreHouses()
        default: true
        }
      }.map(\.rawValue)
    }
  }

  private func makeView() -> WebView {
    let settings = WKWebViewConfiguration()
    settings.userContentController.add(Ears(self), name: "orac")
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
  /// The app shows the pages of the house, and nothing else. When a person
  /// pushes something that leads to another place, that opens in the browser, eg
  /// the page where they sign in to Home Assistant.
  func webView(
    _: WKWebView, decidePolicyFor action: WKNavigationAction
  ) async -> WKNavigationActionPolicy {
    guard let url = action.request.url, let place = Origin(url) else { return .cancel }
    if action.targetFrame != nil, place == address?.origin { return .allow }
    if [.linkActivated, .formSubmitted].contains(action.navigationType) { openInBrowser(url) }
    return .cancel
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

/// A web view keeps whoever hears its page. So it gets these ears, and a window
/// that closes takes its page with it.
private final class Ears: NSObject, WKScriptMessageHandler {
  private weak var pages: Pages?

  init(_ pages: Pages) { self.pages = pages }

  func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
    pages?.heard(message)
  }
}

extension WKWebsiteDataStore {
  /// The pages keep the order of the rooms and the sign-in for the files in
  /// cookies. Those of these houses stay. A cookie counts for a computer with all
  /// its ports, so two houses can share theirs.
  ///
  /// The rest goes for each house, because it only makes a page faster. WebKit has
  /// a list with what each site has kept, but no computer with a name of its own
  /// at home is on it, eg `orac` or `orac.local`.
  func keep(only houses: [House]) async {
    let hosts = houses.compactMap(\.address.origin?.host)
    for cookie in await httpCookieStore.allCookies() where !hosts.contains(cookie.domain) {
      await httpCookieStore.deleteCookie(cookie)
    }
    let rest = Self.allWebsiteDataTypes()
      // The last one is of the open windows, eg what a person has not saved yet.
      .subtracting([WKWebsiteDataTypeCookies, WKWebsiteDataTypeSessionStorage])
    await removeData(ofTypes: rest, modifiedSince: .distantPast)
  }
}

extension Origin {
  @MainActor init?(_ page: WKSecurityOrigin) {
    self.init(scheme: page.protocol, host: page.host, port: page.port == 0 ? nil : page.port)
  }
}
