#if os(iOS)
  import SwiftUI

  /// The app on an iPhone and an iPad. SwiftUI would bring an application of its
  /// own, but this one has to see each finger.
  final class PhoneApp: UIApplication {
    /// The page does not always hear that a finger has gone, and then a held key
    /// would go on. A gesture recogniser cannot say it either: WebKit takes the
    /// finger for the page, and the others hear no more of it.
    override func sendEvent(_ event: UIEvent) {
      super.sendEvent(event)
      guard event.type == .touches, let fingers = event.allTouches,
        fingers.allSatisfy({ $0.phase == .ended || $0.phase == .cancelled })
      else { return }
      for case let window as Window in connectedScenes.map(\.delegate) {
        window.way.pages.tell(.fingers)
      }
    }
  }

  /// What the app does once for all its windows. It takes the fonts of the pages, and
  /// Siri learns the names of the keys, now and each time the list of the houses changes.
  final class Starter: UIResponder, UIApplicationDelegate {
    func application(
      _: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
      Font.takeFromThePages()
      Task { for await _ in Observations({ Houses.shared.all }) { await Siri.shared.learn() } }
      return true
    }

    func application(
      _: UIApplication, configurationForConnecting session: UISceneSession,
      options _: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
      let scene = UISceneConfiguration(name: nil, sessionRole: session.role)
      scene.delegateClass = Window.self
      return scene
    }
  }

  /// A window of the app. An iPad can have more than one, each with its own page. It
  /// tells its `Way` when a person sees it, leaves it, or opens a link that is for the app.
  final class Window: UIResponder, UIWindowSceneDelegate {
    let way = Way()
    var window: UIWindow?

    func scene(
      _ scene: UIScene, willConnectTo _: UISceneSession, options: UIScene.ConnectionOptions
    ) {
      guard let scene = scene as? UIWindowScene else { return }
      scene.sizeRestrictions?.minimumSize = Pages.smallest
      let window = UIWindow(windowScene: scene)
      window.rootViewController = BelowTheButtons(rootView: HouseView(way: way))
      window.makeKeyAndVisible()
      self.window = window
      way.trust.isScreenFree = { [weak window] in
        window?.rootViewController?.presentedViewController == nil
      }
      if options.shortcutItem != nil { way.showList() }
      follow(options.urlContexts)
    }

    /// A person has opened a link that is for the app, eg with the camera.
    func scene(_: UIScene, openURLContexts links: Set<UIOpenURLContext>) { follow(links) }

    private func follow(_ links: Set<UIOpenURLContext>) {
      if let link = links.lazy.compactMap({ TrustLink($0.url) }).first { way.trust.follow(link) }
    }

    /// `Info.plist` has the only action of the app's icon: the way out of a house
    /// that is the wrong one.
    func windowScene(
      _: UIWindowScene, performActionFor _: UIApplicationShortcutItem
    ) async -> Bool {
      way.showList()
      return true
    }

    func sceneDidBecomeActive(_: UIScene) {
      way.wake()
      Task { await Siri.shared.learn() }
    }
    func sceneWillResignActive(_: UIScene) { way.pause() }
    func sceneDidEnterBackground(_: UIScene) {
      way.sleep()
      Keyring.showAgain()
    }
    func sceneDidDisconnect(_: UIScene) { way.sleep() }
  }

  /// A window that is smaller than the screen of an iPad has three buttons of the
  /// system in its corner, over what the app draws. So the app begins below them.
  private final class BelowTheButtons: UIHostingController<HouseView> {
    override func viewWillLayoutSubviews() {
      super.viewWillLayoutSubviews()
      guard let window = view.window else { return }
      let buttons = window.edgeInsets(for: .safeArea(cornerAdaptation: .vertical)).top
      additionalSafeAreaInsets.top = buttons - window.safeAreaInsets.top
    }
  }
#endif
