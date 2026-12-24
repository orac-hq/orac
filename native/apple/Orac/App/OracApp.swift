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
    }
  }

  private struct MacWindow: View {
    @State private var pages = Pages()
    @Environment(\.scenePhase) private var phase

    var body: some View {
      HouseView(pages: pages)
        .onChange(of: phase) {
          if phase == .active { pages.wake() }
          if phase == .background { pages.talk.end() }
        }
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
