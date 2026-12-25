import WebKit

@testable import Orac

/// What the pages of each house keep in a test. Nothing of it is on the disk.
@MainActor
final class MadeUpStores {
  private var stores: [House.ID: WKWebsiteDataStore] = [:]

  func of(_ house: House.ID) -> WKWebsiteDataStore {
    let store = stores[house] ?? .nonPersistent()
    stores[house] = store
    return store
  }
}
