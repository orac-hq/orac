import SwiftUI

/// One window with the pages of a house. While no page is there, the app itself
/// speaks.
struct HouseView: View {
  let pages: Pages
  /// The house that answered last, so a wrong address never stays.
  @AppStorage("house") private var kept = ""
  @State private var typed = ""
  @FocusState private var isTyping

  var body: some View {
    ZStack {
      Color.ink.ignoresSafeArea()
      PagesView(pages: pages)
        .ignoresSafeArea()
        .opacity(pages.stage == .open ? 1 : 0)
      switch Silence(pages.stage, isKnown: isKnown) {
      case .nothing: EmptyView()
      case .address(let isWrong): address(says: Silence.address(isWrong: isWrong).words)
      case let silence: lost(silence)
      }
    }
    .talks(pages.talk)
    .preferredColorScheme(.dark)
    .onAppear {
      typed = kept
      if !kept.isEmpty { open() }
    }
    .onChange(of: pages.stage) {
      if pages.stage == .open { kept = pages.house?.url.absoluteString ?? "" }
    }
  }

  private var isKnown: Bool {
    guard let house = pages.house else { return false }
    return house == House(typed: kept)
  }

  /// The key comes with the second line. It has its place from the start, so the
  /// words do not move.
  private func lost(_ silence: Silence) -> some View {
    block(says: silence.words) {
      Button("Another address") { pages.close() }
        .buttonStyle(KeyStyle())
        .opacity(silence == .down ? 1 : 0)
        .disabled(silence != .down)
        .accessibilityHidden(silence != .down)
    }
  }

  private func address(says words: String) -> some View { block(says: words) { field } }

  private func block(says words: String, @ViewBuilder below: () -> some View) -> some View {
    VStack(spacing: 32) {
      Text(words)
        .font(.display)
        .multilineTextAlignment(.center)
      below()
    }
    .foregroundStyle(Color.quiet)
    .frame(maxWidth: 400)
    .padding(24)
  }

  private var field: some View {
    let name = "Address of Orac"
    return TextField(
      name, text: $typed, prompt: Text(name).foregroundStyle(Color.ink.opacity(0.6))
    )
    .textFieldStyle(.plain)
    .font(.text)
    .foregroundStyle(Color.ink)
    .padding(.horizontal, 16)
    .frame(height: 56)
    .background(Color.paper, in: .rect(cornerRadius: 14))
    .autocorrectionDisabled()
    #if os(iOS)
      .textInputAutocapitalization(.never)
      .keyboardType(.URL)
      .submitLabel(.go)
    #endif
    .focused($isTyping)
    .onAppear { isTyping = true }
    .onSubmit(open)
  }

  private func open() { pages.open(House(typed: typed)) }
}
