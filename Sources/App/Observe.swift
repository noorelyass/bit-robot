import Observation

/// Runs `body` now, then again every time an @Observable property it read changes.
/// Lets AppKit code react to @Observable models the way SwiftUI views do.
@MainActor
func observeChanges(_ body: @escaping @MainActor () -> Void) {
    withObservationTracking {
        body()
    } onChange: {
        // onChange fires before the new value is set; hop to the next
        // main-queue turn so `body` sees the updated value.
        Task { @MainActor in observeChanges(body) }
    }
}
