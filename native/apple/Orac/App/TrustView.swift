import SwiftUI

extension View {
  /// What the app asks and says when a phone wants the trust of a house.
  func trusts(_ trust: Trust) -> some View { modifier(TrustView(trust: trust)) }
}

private struct TrustView: ViewModifier {
  @Bindable var trust: Trust

  func body(content: Content) -> some View {
    content
      .alert(question, isPresented: $trust.isAsking) {
        Button("Don’t Trust", role: .cancel) { trust.answer(false) }
        Button("Trust") { trust.answer(true) }
      }
      .alert(trust.trouble?.words ?? "", isPresented: hasTrouble) {
        Button("OK", role: .cancel) {}
      }
  }

  private var question: String {
    "Trust this \(Trust.device) in “\(trust.house?.name ?? "")”?"
  }

  private var hasTrouble: Binding<Bool> {
    Binding(get: { trust.trouble != nil }, set: { if !$0 { trust.trouble = nil } })
  }
}
