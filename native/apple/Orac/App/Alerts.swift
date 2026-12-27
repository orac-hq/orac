import SwiftUI

extension Binding {
  /// For an alert that shows this thing. When the alert goes, the thing goes too.
  func isThere<Thing: Sendable>() -> Binding<Bool> where Value == Thing? {
    Binding<Bool>(get: { wrappedValue != nil }, set: { if !$0 { wrappedValue = nil } })
  }
}
