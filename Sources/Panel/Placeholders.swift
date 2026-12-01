import SwiftUI

// Temporary stand-ins for tabs that arrive in later phases.

struct FocusTabView: View {
    var body: some View { ComingSoonView(title: "focus", line: "focus sessions are coming soon.") }
}

struct HabitsTabView: View {
    var body: some View { ComingSoonView(title: "habits", line: "habits and streaks are coming soon.") }
}

struct StatsTabView: View {
    var body: some View { ComingSoonView(title: "stats", line: "stats are coming soon.") }
}

struct ChatTabView: View {
    var body: some View { ComingSoonView(title: "chat", line: "chat is coming soon.") }
}

enum RecapKind { case daily, weekly }

struct RecapCardView: View {
    let kind: RecapKind
    let close: () -> Void
    var body: some View { ComingSoonView(title: "recap", line: "recaps are coming soon.") }
}

struct SyncStatusView: View {
    var body: some View { EmptyView() }
}
