import SwiftUI
import WidgetKit

/// What a person puts on the Lock Screen, in the Control Center and on the Home
/// Screen. The system runs it as a program of its own, beside the app.
@main
struct Keys: WidgetBundle {
  init() { Font.takeFromThePages() }

  var body: some Widget {
    OneKey()
    FourKeys()
  }
}
