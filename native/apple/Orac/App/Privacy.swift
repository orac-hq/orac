import SwiftUI

/// The way to the page that says what goes to whom. It opens in the browser.
struct Privacy: View {
  /// The text of `PRIVACY.md` on Orac's own site. The App Store leads to this address too, so
  /// the page has to stay there.
  nonisolated static let page = URL(string: "https://builtwithorac.dev/privacy")

  var body: some View {
    if let page = Self.page { Link("Privacy", destination: page) }
  }
}
