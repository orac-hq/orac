import OSLog
import WebKit

/// The picture of a camera. It comes straight from the camera to this device, and
/// Orac only brings the two together. WebKit has all that this needs. So a web view
/// shows it, with a page of the app's own. No page of the house can see into it.
@MainActor
final class LivePicture: NSObject {
  let view: WKWebView
  /// Hears once a second that the picture moves.
  var moves: () -> Void = {}

  /// It ends when the page is there.
  private let loading: AsyncStream<Never>
  private let isThere: AsyncStream<Never>.Continuation

  init(page: String = LivePicture.page) {
    let settings = WKWebViewConfiguration()
    settings.websiteDataStore = .nonPersistent()
    settings.mediaTypesRequiringUserActionForPlayback = []
    // The picture stays in the app. So it goes to no TV, and into no small window over
    // another app.
    settings.allowsAirPlayForMediaPlayback = false
    #if os(iOS)
      settings.allowsPictureInPictureMediaPlayback = false
      settings.allowsInlineMediaPlayback = true
    #endif
    view = WKWebView(frame: .zero, configuration: settings)
    (loading, isThere) = AsyncStream.makeStream()
    super.init()
    settings.userContentController.add(Ears(self), name: "moves")
    view.navigationDelegate = self
    view.underPageBackgroundColor = .black
    #if DEBUG
      view.isInspectable = true
    #endif
    #if os(iOS)
      view.isOpaque = false
      view.backgroundColor = .black
      view.isUserInteractionEnabled = false
      view.scrollView.contentInsetAdjustmentBehavior = .never
    #endif
    view.loadHTMLString(page, baseURL: nil)
  }

  private static let page: String = {
    guard let file = Bundle.main.url(forResource: "LivePicture", withExtension: "html"),
      let page = try? String(contentsOf: file, encoding: .utf8)
    else { fatalError("The app has no LivePicture.html") }
    return page
  }()

  /// The text with which this device asks for the picture. Only some cameras want a
  /// `channel` in it.
  func offer(with channel: String?) async throws -> String {
    for await _ in loading {}
    let offer = try await view.callAsyncJavaScript(
      "return await offer(channel)", arguments: ["channel": channel ?? NSNull()],
      contentWorld: .page)
    guard let offer = offer as? String else { throw WKError(.javaScriptResultTypeIsUnsupported) }
    return offer
  }

  /// One line of what Orac says, as JSON.
  func hear(_ line: String) {
    view.callAsyncJavaScript(
      "await hear(JSON.parse(line))", arguments: ["line": line], in: nil, in: .page
    ) {
      if case .failure(let why) = $0 {
        Logger().error("The picture of a camera: \(why.forTheLog, privacy: .public)")
      }
    }
  }

  /// The page goes, and its line to the camera with it.
  func end() { view.loadHTMLString("", baseURL: nil) }
}

extension LivePicture: WKNavigationDelegate {
  func webView(_: WKWebView, didFinish _: WKNavigation?) { isThere.finish() }

  /// The system can end a page to save memory. Then nothing moves any more, and the
  /// next try has a new one.
  func webViewWebContentProcessDidTerminate(_: WKWebView) { isThere.finish() }
}

/// A web view keeps whoever hears its page.
private final class Ears: NSObject, WKScriptMessageHandler {
  private weak var picture: LivePicture?

  init(_ picture: LivePicture) { self.picture = picture }

  func userContentController(_: WKUserContentController, didReceive _: WKScriptMessage) {
    picture?.moves()
  }
}
