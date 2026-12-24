extension Task where Success == Void, Failure == any Error {
  /// Does something after a while, if nobody cancels it before.
  @MainActor static func later(
    _ time: Duration, _ act: @escaping @MainActor () -> Void
  ) -> Self {
    Task {
      try await Task<Never, Never>.sleep(for: time)
      // The time can end just before somebody cancels it. Then the sleep does not
      // throw, and this comes after the cancel.
      try Task<Never, Never>.checkCancellation()
      act()
    }
  }
}
