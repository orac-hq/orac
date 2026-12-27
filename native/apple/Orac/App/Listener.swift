import WebKit

/// Hears what a page says to the app. A web view keeps whoever hears its page. So it
/// gets one of these, and whoever makes one holds itself only weakly in `hear`. Then a
/// window that closes takes its page with it.
final class Listener: NSObject, WKScriptMessageHandler {
  private let hear: (WKScriptMessage) -> Void

  init(_ hear: @escaping (WKScriptMessage) -> Void) { self.hear = hear }

  func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
    hear(message)
  }
}
