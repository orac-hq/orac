import AppKit

/// What VoiceOver does to each app when it starts. Without that, SwiftUI says nothing
/// about its views.
@MainActor func setVoiceOver(_ isOn: Bool) {
  // By its name, because AppKit marks this call as old. VoiceOver still uses it.
  let call = NSSelectorFromString("accessibilitySetValue:forAttribute:")
  NSApplication.shared.perform(call, with: isOn, with: "AXEnhancedUserInterface")
}

/// What VoiceOver gets of this part of the app. The parts of SwiftUI have the methods
/// for it, and not the protocol.
@MainActor func read(_ part: AnyObject) -> [AnyObject] {
  [part] + (part.accessibilityChildren?() ?? []).flatMap { read($0 as AnyObject) }
}
