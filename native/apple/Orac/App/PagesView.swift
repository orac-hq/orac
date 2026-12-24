import SwiftUI
import WebKit

#if os(iOS)
  final class WebView: WKWebView {
    /// The bar with the arrows above the keyboard. The pages need none.
    override var inputAccessoryView: UIView? { nil }
  }

  struct PagesView: UIViewRepresentable {
    let pages: Pages

    func makeUIView(context _: Context) -> WebView { pages.view }
    func updateUIView(_: WebView, context _: Context) {}
  }
#else
  typealias WebView = WKWebView

  struct PagesView: NSViewRepresentable {
    let pages: Pages

    func makeNSView(context _: Context) -> WebView { pages.view }
    func updateNSView(_: WebView, context _: Context) {}
  }
#endif
