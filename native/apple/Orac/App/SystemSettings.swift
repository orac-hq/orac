import SwiftUI

/// Where a person lets the app use something. On an iPhone and an iPad, the app has one
/// page for all of it in the settings of the system.
@MainActor
enum SystemSettings: String {
  case localNetwork = "Privacy_LocalNetwork"
  case microphone = "Privacy_Microphone"

  var url: URL? {
    #if os(iOS)
      URL(string: UIApplication.openSettingsURLString)
    #else
      URL(string: "x-apple.systempreferences:com.apple.preference.security?\(rawValue)")
    #endif
  }
}
