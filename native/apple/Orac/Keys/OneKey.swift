import AppIntents
import SwiftUI
import WidgetKit

/// A key for the Lock Screen, the Control Center and the Action button. It shows if its
/// thing is on, and that can be old. So a push on it is a `TurnKey`, and `Key.turn` says
/// what that does.
struct OneKey: ControlWidget {
  var body: some ControlWidgetConfiguration {
    AppIntentControlConfiguration(kind: "key", provider: Provider()) { now in
      ControlWidgetToggle(isOn: now?.isLit ?? false, action: TurnKey(now?.key)) {
        Label(
          now?.key.name ?? "Button",
          systemImage: now?.trouble?.picture ?? now?.key.picture ?? Key.anyPicture)
      } valueLabel: { _ in
        Text(now?.trouble?.words ?? now?.key.room ?? "")
      }
      .tint(.lit)
      .disabled(now == nil)
    }
    .displayName("Button")
    .promptsForUserConfiguration()
  }

  struct ChooseKey: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Button"
    static let isDiscoverable = false

    @Parameter(title: "Button") var key: Key?
  }

  /// It is `nil` until the person has chosen a key.
  private struct Provider: AppIntentControlValueProvider {
    func previewValue(configuration: ChooseKey) -> Key.Now? {
      configuration.key.map { .init(key: $0, state: nil) }
    }

    func currentValue(configuration: ChooseKey) async -> Key.Now? {
      guard let key = configuration.key else { return nil }
      return await Keyring().now(key)
    }
  }
}
