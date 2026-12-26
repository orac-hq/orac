import Accessibility
import SwiftUI

/// One window with the pages of a house. While no page is there, the app itself
/// speaks. The page of a camera is the app's own too.
struct HouseView: View {
  let way: Way

  var body: some View {
    ZStack {
      Color.ink.ignoresSafeArea()
      PageView(view: way.pages.view)
        .id(ObjectIdentifier(way.pages.view))
        .ignoresSafeArea()
        .opacity(way.silence == nil ? 1 : 0)
        // A new page hears a moment late how high the clock is, and then it moves
        // down. Nobody sees that while the page is still faint.
        .animation(way.silence == nil ? .easeIn(duration: 0.15) : nil, value: way.silence == nil)
        .accessibilityHidden(way.silence != nil || way.camera != nil)
      if let camera = way.camera {
        CameraView(camera: camera).id(ObjectIdentifier(camera))
      } else if let silence = way.silence {
        switch silence {
        case .nothing: EmptyView()
        case .starting: Starting()
        case .looking, .which: Which(way: way, silence: silence)
        case .reconnecting, .down: Lost(way: way, silence: silence)
        }
      }
    }
    .talks(way.pages.talk)
    .trusts(way.trust)
    .preferredColorScheme(.dark)
    .onAppear(perform: way.wake)
    .onDisappear(perform: way.sleep)
    .onChange(of: way.silence == nil && way.camera == nil, initial: true) {
      if $1 { way.pages.takeKeyboard() }
    }
    .onChange(of: way.camera == nil) { if !$1 { way.pages.giveKeyboardBack() } }
    .onChange(of: way.silence?.alert) { if let words = $1 { VoiceOver.say(words) } }
    // The Action button works also while the app is in front.
    .onChange(of: way.questions.waiting) { way.askPage() }
  }
}

@MainActor enum VoiceOver {
  /// VoiceOver hears of new words on the screen only when the app tells it. A page
  /// does that itself.
  static func say(_ words: String) {
    var words = AttributedString(words)
    words.accessibilitySpeechAnnouncementPriority = .high
    AccessibilityNotification.Announcement(words).post()
  }
}

/// The first start. The icon is so high that Apple's question does not cover it.
private struct Starting: View {
  var body: some View {
    VStack {
      Color.clear.containerRelativeFrame(.vertical) { height, _ in height * 0.18 }
      Image(.orac)
        .resizable()
        .frame(width: 88, height: 88)
        .clipShape(.rect(cornerRadius: 21))
        .accessibilityLabel("Orac")
      Spacer()
    }
    .ignoresSafeArea()
  }
}

private struct Lost: View {
  let way: Way
  let silence: Silence

  /// The key comes with the second line. It has its place from the start, so the
  /// words do not move.
  var body: some View {
    VStack(spacing: 32) {
      Words(silence.words)
      Keys(way: way, houses: silence == .down ? way.strangers : [])
      Button("Another address", action: way.showList)
        .buttonStyle(KeyStyle())
        .opacity(silence == .down ? 1 : 0)
        .disabled(silence != .down)
        .accessibilityHidden(silence != .down)
    }
    .frame(maxWidth: 400)
    .padding(24)
  }
}

/// The list of the houses, and the field for an address. While the app looks for the
/// first house, the field has its place already, so the words do not move.
private struct Which: View {
  let way: Way
  let silence: Silence
  @State private var typed = ""
  @Environment(\.openURL) private var openURL

  var body: some View {
    ScrollView {
      VStack(spacing: 32) {
        VStack(spacing: 12) {
          Words(silence.words)
          if let help = silence.help {
            Text(help).font(.text).multilineTextAlignment(.center).foregroundStyle(Color.quiet)
          }
        }
        Keys(way: way, houses: silence == .looking ? [] : way.houses.all + way.strangers)
        if silence == .which(.notAllowed), let settings = Self.settings {
          Button("Settings") { openURL(settings) }.buttonStyle(KeyStyle())
        }
        field
          .opacity(silence == .looking ? 0 : 1)
          .disabled(silence == .looking)
          .accessibilityHidden(silence == .looking)
      }
      .frame(maxWidth: 400)
      .padding(24)
      .frame(maxWidth: .infinity)
    }
    .defaultScrollAnchor(.center)
    .scrollBounceBehavior(.basedOnSize)
  }

  private var field: some View {
    let name = "Address of Orac"
    return TextField(
      name, text: $typed, prompt: Text(name).foregroundStyle(Color.ink.opacity(0.6))
    )
    .accessibilityLabel(name)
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
    .onSubmit { way.open(typed: typed) }
  }

  /// Where a person lets the app use the home network.
  private static let settings = {
    #if os(iOS)
      URL(string: UIApplication.openSettingsURLString)
    #else
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")
    #endif
  }()
}

private struct Words: View {
  let words: String

  init(_ words: String) { self.words = words }

  var body: some View {
    if !words.isEmpty {
      Text(words)
        .font(.display)
        .multilineTextAlignment(.center)
        .foregroundStyle(Color.quiet)
    }
  }
}

/// One key for each house, with its name. A long push on one that the person has
/// opened before takes it off the list.
private struct Keys: View {
  let way: Way
  let houses: [House]

  var body: some View {
    if !houses.isEmpty {
      VStack(spacing: 12) {
        ForEach(houses) { house in
          Button {
            way.choose(house)
          } label: {
            Text(house.name).frame(maxWidth: .infinity)
          }
          .buttonStyle(KeyStyle(isChosen: house.id == way.house?.id))
          .contextMenu {
            if way.houses.all.contains(house) {
              Button("Forget", role: .destructive) { way.houses.forget(house) }
            }
          }
        }
      }
    }
  }
}
