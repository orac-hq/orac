import CoreText
import SwiftUI

// The app writes with the pages' own fonts. Its colours are in
// `Colours.xcassets`, and a test compares them with those of the pages.
extension Font {
  /// For what a person reads first.
  static let display = custom("SpaceGroteskLight-Bold", size: 28, relativeTo: .title)

  static let text = custom("Inter", size: 18, relativeTo: .body).weight(.semibold)

  /// For the keys of the Home Screen. Their room is as big as the system says, so
  /// the words do not grow with the text size of the person.
  static func title(_ size: CGFloat) -> Font { custom("SpaceGroteskLight-Bold", fixedSize: size) }
  static func line(_ size: CGFloat) -> Font { custom("Inter", fixedSize: size).weight(.medium) }

  static func takeFromThePages() {
    let fonts = Bundle.main.urls(forResourcesWithExtension: "woff2", subdirectory: "fonts") ?? []
    CTFontManagerRegisterFontURLs(fonts as CFArray, .process, true, nil)
  }
}

extension Key {
  /// An activity and the Off of a room have a shade of their own, as on the pages.
  var shade: Color { hasSwitch ? .brick : .activity }
}

/// A key looks as it does on the pages. The one that is chosen is light.
struct KeyStyle: ButtonStyle {
  var isChosen = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.text)
      .foregroundStyle(isChosen ? Color.ink : .paper)
      .padding(.horizontal, 24)
      .frame(minHeight: 56)
      .background(isChosen ? Color.paper : .brick, in: .rect(cornerRadius: 14))
      .opacity(configuration.isPressed ? 0.6 : 1)
  }
}

extension View {
  /// It keeps its place while it is not there. Nobody sees it then, and nobody can push it
  /// or hear it.
  func shown(_ isThere: Bool) -> some View {
    opacity(isThere ? 1 : 0).disabled(!isThere).accessibilityHidden(!isThere)
  }
}
