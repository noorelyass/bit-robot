import SwiftUI
import RobotKit

enum RecapKind { case daily, weekly }

/// The daily / weekly recap card, shown over the panel.
struct RecapCardView: View {
    @Environment(StatsService.self) private var stats
    @Environment(PaletteProvider.self) private var palettes
    @Environment(AIService.self) private var ai
    let kind: RecapKind
    let close: () -> Void

    var body: some View {
        let recap = kind == .daily ? stats.dailyRecap() : stats.weeklyRecap()
        let key = stats.recapKey(kind == .daily ? .daily : .weekly)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    RobotBadge(palette: palettes.palette, size: 32)
                    PixelText(text: recap.title, scale: 2.5)
                    Spacer()
                    Button("Done", action: close).keyboardShortcut(.cancelAction)
                }

                HStack(spacing: 8) {
                    ForEach(recap.stats) { s in
                        VStack(spacing: 2) {
                            PixelText(text: s.value, scale: 2).foregroundStyle(.tint)
                            Text(s.label).font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.4)))
                    }
                }

                if let ai = stats.aiRecaps[key] {
                    Text(ai)
                        .font(.callout)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(.tint.opacity(0.1)))
                } else if stats.aiRecapLoading.contains(key) {
                    HStack { ProgressView().controlSize(.small); Text("writing your recap…").font(.caption).foregroundStyle(.secondary) }
                }

                section("wins", recap.wins, empty: kind == .daily ? "tomorrow's a new day." : "a quiet week. that's allowed.",
                        icon: "star.fill", color: .yellow)
                section(kind == .daily ? "rolling over to tomorrow" : "keeps slipping", recap.rollingOver,
                        empty: "nothing left over. clean slate.", icon: "arrow.uturn.right", color: .orange)
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
        .task { ai.writeRecap(kind) }
    }

    private func section(_ title: String, _ items: [String], empty: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            PixelSectionHeader(title: title)
            if items.isEmpty {
                Text(empty).font(.callout).foregroundStyle(.secondary)
            }
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                Label(item, systemImage: icon)
                    .font(.callout)
                    .labelStyle(TintedIconLabelStyle(color: color))
            }
        }
    }
}

private struct TintedIconLabelStyle: LabelStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            configuration.icon.foregroundStyle(color).font(.caption)
            configuration.title
        }
    }
}
