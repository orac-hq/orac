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
        window.pages.tell(.fingers)
      }
    }
  }

  final class Starter: UIResponder, UIApplicationDelegate {
    func application(
      _: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
      Font.takeFromThePages()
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

  /// An iPad can have more than one, each with its own page.
  final class Window: UIResponder, UIWindowSceneDelegate {
    let pages = Pages()
    var window: UIWindow?

    func scene(
      _ scene: UIScene, willConnectTo _: UISceneSession, options _: UIScene.ConnectionOptions
    ) {
      guard let scene = scene as? UIWindowScene else { return }
      let window = UIWindow(windowScene: scene)
      window.rootViewController = UIHostingController(rootView: HouseView(pages: pages))
      window.makeKeyAndVisible()
      self.window = window
    }

    func sceneDidBecomeActive(_: UIScene) { pages.wake() }
    func sceneDidEnterBackground(_: UIScene) { pages.talk.end() }
  }
#endif
