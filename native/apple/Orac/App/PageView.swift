import SwiftUI
import WebKit

#if os(iOS)
  final class WebView: WKWebView {
    /// The bar with the arrows above the keyboard. The pages need none.
    override var inputAccessoryView: UIView? { nil }
  }

  struct PageView: UIViewRepresentable {
    let view: WKWebView

    func makeUIView(context _: Context) -> WKWebView { view }
    func updateUIView(_: WKWebView, context _: Context) {}
  }
#else
  final class WebView: WKWebView {
    /// One click pushes a key, also while another app is in front.
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

    /// The page begins below the three buttons of the window. WebKit gives the
    /// strip behind them the colour that the page has at its top.
    override func layout() {
      super.layout()
      obscuredContentInsets.top = safeAreaInsets.top
    }
  }

  struct PageView: NSViewRepresentable {
    let view: WKWebView

    func makeNSView(context _: Context) -> WKWebView { view }
    func updateNSView(_: WKWebView, context _: Context) {}
  }
#endif
