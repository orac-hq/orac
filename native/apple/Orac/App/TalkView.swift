import SwiftUI

extension View {
  /// What the app itself asks and says when a person talks to Claude.
  func talks(_ talk: Talk) -> some View { modifier(TalkView(talk: talk)) }
}

private struct TalkView: ViewModifier {
  @Bindable var talk: Talk
  @Environment(\.openURL) private var openURL

  func body(content: Content) -> some View {
    content
      .alert("Talk to Claude?", isPresented: $talk.isAsking) {
        Button("Don’t Allow", role: .cancel) { talk.answer(false) }
        Button("Allow") { talk.answer(true) }
      } message: {
        Text(
          "What you say goes to Anthropic, the company that makes Claude. So do the names in your house, what is on, and what plays."
        )
      }
      .alert(talk.trouble?.words ?? "", isPresented: hasTrouble) {
        if talk.trouble == .notAllowed, let settings = Self.settings {
          Button("Settings") { openURL(settings) }
        }
        Button("OK", role: .cancel) {}
      }
  }

  private var hasTrouble: Binding<Bool> {
    Binding(get: { talk.trouble != nil }, set: { if !$0 { talk.trouble = nil } })
  }

  /// Where a person lets the app use the microphone.
  private static let settings = {
    #if os(iOS)
      URL(string: UIApplication.openSettingsURLString)
    #else
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
    #endif
  }()
}
