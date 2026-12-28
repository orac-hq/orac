import SwiftUI

/// Where the app begins: `PhoneApp` on an iPhone and an iPad, and `MacApp` on a Mac.
/// It does not leave the start to SwiftUI, because a phone needs an application of our own
/// there, and the tests run in an app with no window.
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
  #if DEBUG
    /// What the tests run in. It has no window and no place in the Dock, and it
    /// never takes the keyboard from the person at this Mac.
    private struct TestHost: App {
      init() { NSApplication.shared.setActivationPolicy(.prohibited) }

      var body: some Scene { Settings { EmptyView() } }
    }
  #endif
#endif
