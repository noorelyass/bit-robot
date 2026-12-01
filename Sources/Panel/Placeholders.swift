import SwiftUI

// Temporary stand-ins for tabs that arrive in later phases.

struct ChatTabView: View {
    var body: some View { ComingSoonView(title: "chat", line: "chat is coming soon.") }
}

struct SyncStatusView: View {
    var body: some View { EmptyView() }
}
