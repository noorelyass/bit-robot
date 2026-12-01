import SwiftUI
import RobotKit

/// The panel's chrome: header, tab bar, and the active tab.
struct PanelRootView: View {
    @Environment(PanelState.self) private var state
    @Environment(PaletteProvider.self) private var palettes
    @Environment(AppSettings.self) private var settings
    let openSettings: () -> Void
    let close: () -> Void

    var body: some View {
        @Bindable var state = state
        VStack(spacing: 0) {
            header
            tabBar
            Divider().opacity(0.5)
            ZStack {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let overlay = state.overlay {
                    overlayView(overlay)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .frame(width: PanelController.size.width, height: PanelController.size.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palettes.palette.uiAccent.color.opacity(0.35), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .tint(palettes.palette.uiAccent.color)
        .animation(.easeOut(duration: 0.18), value: state.overlay)
    }

    private var header: some View {
        HStack(spacing: 8) {
            RobotBadge(palette: palettes.palette, size: 26)
            PixelText(text: settings.displayName.lowercased(), scale: 2)
            Spacer()
            SyncStatusView()
            Button(action: openSettings) {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Settings")
            .accessibilityLabel("Settings")
            Button(action: close) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help("Close (Esc)")
            .accessibilityLabel("Close panel")
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private var tabBar: some View {
        @Bindable var state = state
        return HStack(spacing: 2) {
            ForEach(PanelTab.allCases) { tab in
                Button {
                    state.tab = tab
                    state.overlay = nil
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 13, weight: .medium))
                        Text(tab.rawValue)
                            .font(.caption2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .foregroundStyle(state.tab == tab ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(state.tab == tab ? AnyShapeStyle(.tint.opacity(0.14)) : AnyShapeStyle(.clear))
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(PanelTab.allCases.firstIndex(of: tab)! + 1)")), modifiers: .command)
                .accessibilityLabel(tab.rawValue)
                .accessibilityAddTraits(state.tab == tab ? .isSelected : [])
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private var content: some View {
        switch state.tab {
        case .today: TodayView()
        case .focus: FocusTabView()
        case .habits: HabitsTabView()
        case .stats: StatsTabView()
        case .chat: ChatTabView(openSettings: openSettings)
        }
    }

    @ViewBuilder
    private func overlayView(_ overlay: PanelOverlay) -> some View {
        switch overlay {
        case .dailyRecap: RecapCardView(kind: .daily) { state.overlay = nil }
        case .weeklyRecap: RecapCardView(kind: .weekly) { state.overlay = nil }
        case .planDay: PlanReviewView { state.overlay = nil }
        }
    }
}

/// Placeholder used by tabs that aren't built yet.
struct ComingSoonView: View {
    let title: String
    let line: String

    var body: some View {
        VStack(spacing: 10) {
            PixelText(text: title, scale: 2).foregroundStyle(.secondary)
            Text(line).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding()
    }
}
