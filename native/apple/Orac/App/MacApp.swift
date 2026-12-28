#if os(macOS)
  import SwiftUI

  /// The app on a Mac: windows with the pages, and the keys of one room in the
  /// menu bar.
  struct MacApp: App {
    private static let window = "house"

    init() { Font.takeFromThePages() }

    var body: some Scene {
      WindowGroup(id: Self.window) { MacWindow() }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 800, height: 526)
        .commands {
          CommandGroup(after: .newItem) { AnotherAddress() }
          CommandGroup(replacing: .appSettings) { ToClaude() }
          CommandGroup(replacing: .help) { Privacy() }
        }
      MenuBarExtra {
        MenuBar()
      } label: {
        Image(nsImage: .menuBar).accessibilityLabel("Orac")
      }
      .menuBarExtraStyle(.window)
    }

    /// Brings a window with the pages to the front, or opens the first one.
    static func comeToTheFront(_ openWindow: OpenWindowAction) {
      NSApp.unhideWithoutActivation()
      if let window = inFront ?? NSApp.windows.first(where: \.isMiniaturized) {
        window.makeKeyAndOrderFront(nil)
      } else {
        openWindow(id: window)
      }
      NSApp.activate()
    }

    /// The window with the pages that is in front of the other ones.
    static var inFront: NSWindow? { NSApp.orderedWindows.first(where: \.canBecomeMain) }
  }

  private struct MacWindow: View {
    @State private var way = Way()
    @Environment(\.scenePhase) private var phase

    var body: some View {
      HouseView(way: way)
        .frame(minWidth: Pages.smallest.width, minHeight: Pages.smallest.height)
        .focusedSceneValue(way)
        .onChange(of: phase) { if phase == .active { way.wake() } else { way.pause() } }
        .onReceive(Self.news(NSWindow.didChangeOcclusionStateNotification)) { covered in
          guard let window = way.pages.view.window, window == covered.object as? NSWindow
          else { return }
          if window.occlusionState.contains(.visible) { way.wake() } else { way.sleep() }
        }
        // The person can still see the window, but they do something else.
        .onReceive(Self.news(NSApplication.didResignActiveNotification)) { _ in
          way.pages.talk.leaveApp()
        }
    }

    private static func news(_ name: Notification.Name) -> NotificationCenter.Publisher {
      NotificationCenter.default.publisher(for: name)
    }
  }

  /// The switch that an iPhone has in its settings. A person takes back with it
  /// what they have allowed.
  struct ToClaude: View {
    nonisolated static let name = "Send What I Say to Claude"
    @AppStorage(Talk.yes) private var isAllowed = false

    var body: some View { Toggle(Self.name, isOn: $isAllowed) }
  }

  /// The way out of a house that is the wrong one, as on the icon of an iPhone.
  private struct AnotherAddress: View {
    @FocusedValue(Way.self) private var way

    var body: some View {
      Button("Another Address") { way?.showList() }.disabled(way == nil)
    }
  }

  extension NSImage {
    /// Orac's icon, as large as the menu bar has it.
    fileprivate static var menuBar: NSImage {
      NSImage(size: .init(width: 18, height: 18), flipped: false) { place in
        NSBezierPath(roundedRect: place, xRadius: 4, yRadius: 4).addClip()
        NSImage(resource: .orac).draw(in: place)
        return true
      }
    }
  }
#endif
