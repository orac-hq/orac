import Foundation
import OSLog

/// What the app remembers, by name.
extension UserDefaults {
  /// On an iPhone and an iPad, the keys outside the pages are a program of their
  /// own. So what both need is in a folder that they share.
  static var common: UserDefaults {
    #if os(iOS)
      guard let group = Bundle.main.object(forInfoDictionaryKey: "OracGroup") as? String,
        let common = UserDefaults(suiteName: group)
      else { preconditionFailure("Info.plist does not name the folder that the app shares") }
      return common
    #else
      return .standard
    #endif
  }

  func recall<Thing: Decodable>(_ name: String) -> Thing? {
    guard let data = data(forKey: name) else { return nil }
    do { return try JSONDecoder().decode(Thing.self, from: data) } catch {
      Logger().error(
        """
        The app cannot read what it has kept as \(name, privacy: .public): \
        \(error.forTheLog, privacy: .public)
        """)
      return nil
    }
  }

  func keep(_ thing: some Encodable, as name: String) {
    do { set(try JSONEncoder().encode(thing), forKey: name) } catch {
      Logger().error(
        "The app cannot keep \(name, privacy: .public): \(error.forTheLog, privacy: .public)")
    }
  }
}
