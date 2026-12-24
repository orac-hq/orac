import SwiftUI

@main
enum Main {
  @MainActor static func main() {
    #if os(iOS)
      _ = UIApplicationMain(
        CommandLine.argc, CommandLine.unsafeArgv, NSStringFromClass(PhoneApp.self),
        NSStringFromClass(Starter.self))
    #else
      #if DEBUG
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
          return TestHost.main()
        }
      #endif
      MacApp.main()
    #endif
  }
}

#if os(macOS)
  struct MacApp: App {
    init() { Font.takeFromThePages() }

    var body: some Scene {
      WindowGroup { MacWindow() }
        .defaultSize(width: 390, height: 780)
        .commands { CommandGroup(after: .newItem) { AnotherAddress() } }
    }
  }

  private struct MacWindow: View {
    @State private var way = Way()
    @Environment(\.scenePhase) private var phase

    var body: some View {
      HouseView(way: way)
        .focusedSceneValue(way)
        .onChange(of: phase, initial: true) {
          switch phase {
          case .active: way.wake()
          case .background: way.sleep()
          default: way.pause()
          }
        }
        // A window that is still in sight does not go to the background.
        .onReceive(NotificationCenter.default.publisher(for: leaving)) { _ in
          way.pages.talk.leaveApp()
        }
    }

    private let leaving = NSApplication.didResignActiveNotification
  }

  /// The way out of a house that is the wrong one, as on the icon of an iPhone.
  private struct AnotherAddress: View {
    @FocusedValue(Way.self) private var way

    var body: some View {
      Button("Another Address") { way?.showList() }.disabled(way == nil)
    }
  }

  #if DEBUG
    /// What the tests run in. It has no window and no place in the Dock, and it
    /// never takes the keyboard from the person at this Mac.
    private struct TestHost: App {
      init() { NSApplication.shared.setActivationPolicy(.prohibited) }

      var body: some Scene { Settings { EmptyView() } }
    }
  #endif
#endif
