import CoreText
import SwiftUI

// The app writes with the pages' own fonts. Its colours are in
// `Colours.xcassets`, and a test compares them with those of the pages.
extension Font {
  static let (titles, lines) = ("SpaceGroteskLight-Bold", "Inter")

  /// For what a person reads first.
  static let display = custom(titles, size: 28, relativeTo: .title)

  static let text = custom(lines, size: 18, relativeTo: .body).weight(.semibold)

  /// For the keys of the Home Screen. Their room is as big as the system says, so
  /// the words do not grow with the text size of the person.
  static func title(_ size: CGFloat) -> Font { custom(titles, fixedSize: size) }
  static func line(_ size: CGFloat) -> Font { custom(lines, fixedSize: size).weight(.medium) }

  static func takeFromThePages() {
    let fonts = Bundle.main.urls(forResourcesWithExtension: "woff2", subdirectory: "fonts") ?? []
    CTFontManagerRegisterFontURLs(fonts as CFArray, .process, true, nil)
  }
}

extension Key {
  /// An activity and the Off of a room have a shade of their own, as on the pages.
  var shade: Color { hasSwitch ? .brick : .activity }
}

extension Shape where Self == RoundedRectangle {
  /// The corners of a key.
  static var key: Self { .rect(cornerRadius: 14) }
}

/// The keys of a room in little space: on the Home Screen, and in the menu bar of a Mac.
enum SmallKeys {
  /// For the name of the room, for that of a key, and for what stands beside or below it.
  static let (room, name, more) = (Font.title(17), Font.title(16), Font.line(13))
  /// Below the name of the room, between two keys, and from an edge to what is in it.
  static let (belowRoom, gap, edge) = (10.0, 6.0, 14.0)
}

/// Orac's icon. The corners are as round as those of an app, for each size.
struct OracIcon: View {
  let size: CGFloat

  var body: some View {
    Image(.orac)
      .resizable()
      .frame(width: size, height: size)
      .clipShape(.rect(cornerRadius: (size * 0.236).rounded()))
      .accessibilityLabel("Orac")
  }
}

/// A key looks as it does on the pages. The one that is chosen is light.
struct KeyStyle: ButtonStyle {
  static let height = 56.0

  var isChosen = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.text)
      .foregroundStyle(isChosen ? Color.ink : .paper)
      .padding(.horizontal, 24)
      .frame(minHeight: Self.height)
      .background(isChosen ? Color.paper : .brick, in: .key)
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
