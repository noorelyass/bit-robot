import SwiftUI
import RobotKit

struct ChatTabView: View {
    @Environment(AIService.self) private var ai
    @Environment(PaletteProvider.self) private var palettes
    @Environment(AppSettings.self) private var settings
    @Environment(PanelState.self) private var panelState
    let openSettings: () -> Void

    @State private var input = ""
    @FocusState private var focused: Bool

    var body: some View {
        if !ai.isConfigured {
            VStack(spacing: 10) {
                Spacer()
                RobotBadge(palette: palettes.palette, size: 48)
                PixelText(text: "my brain is offline", scale: 2)
                Text("add an Anthropic API key in Settings to chat, plan your day, and get recaps in my voice. everything else works without it.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Open Settings", action: openSettings).buttonStyle(.borderedProminent)
                Spacer()
            }
            .padding(20)
        } else {
            VStack(spacing: 0) {
                messages
                if ai.overBudget {
                    Label("you're past this month's AI budget ($\(String(format: "%.2f", ai.monthSpend))).",
                          systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange).padding(.horizontal, 12).padding(.top, 4)
                }
                inputBar
            }
            .onAppear { focused = true }
        }
    }

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if ai.chat.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("ask me anything about your day.").foregroundStyle(.secondary)
                            ForEach(["what should i do next?", "add a task to call mom tmr 6pm", "move my lowest priority task to friday", "start a focus session on my top task"], id: \.self) { s in
                                Button(s) { ai.send(s) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                        }
                        .padding(.top, 8)
                    }
                    ForEach(ai.chat) { item in
                        row(item).id(item.id)
                    }
                    if ai.isThinking {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("thinking…").font(.caption).foregroundStyle(.secondary)
                        }
                        .id("thinking")
                    }
                }
                .padding(12)
            }
            .onChange(of: ai.chat.count) { _, _ in
                withAnimation { proxy.scrollTo(ai.chat.last?.id, anchor: .bottom) }
            }
        }
    }

    @ViewBuilder
    private func row(_ item: AIService.ChatItem) -> some View {
        switch item {
        case .user(_, let text):
            HStack {
                Spacer(minLength: 40)
                Text(text)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10).fill(.tint.opacity(0.2)))
                    .textSelection(.enabled)
            }
        case .robot(_, let text):
            HStack(alignment: .top, spacing: 6) {
                RobotBadge(palette: palettes.palette, size: 20)
                Text(text)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.6)))
                    .textSelection(.enabled)
                Spacer(minLength: 30)
            }
        case .note(_, let text):
            Text(text).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        case .action(let action):
            ActionCard(action: action)
        }
    }

    private var inputBar: some View {
        HStack(spacing: 6) {
            TextField("talk to \(settings.displayName.lowercased())…", text: $input, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.plain)
                .focused($focused)
                .onSubmit(send)
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill").font(.title2)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || ai.isThinking)
            .accessibilityLabel("Send")
            Menu {
                Button("Clear chat") { ai.clearChat() }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(10)
        .background(.quaternary.opacity(0.4))
    }

    private func send() {
        ai.send(input)
        input = ""
    }
}

/// "the robot wants to do X" with Confirm / Cancel.
struct ActionCard: View {
    let action: AIService.PendingAction

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(action.summary, systemImage: "hand.raised")
                .font(.callout)
            switch action.state {
            case .waiting:
                HStack {
                    Button("Confirm") { action.decide(true) }.buttonStyle(.borderedProminent)
                    Button("Cancel") { action.decide(false) }
                }
                .controlSize(.small)
            case .approved:
                Label("done", systemImage: "checkmark").font(.caption).foregroundStyle(.green)
            case .declined:
                Label("cancelled", systemImage: "xmark").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).strokeBorder(.tint.opacity(0.5)))
    }
}

/// Plan my day: review before anything changes.
struct PlanReviewView: View {
    @Environment(AIService.self) private var ai
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                PixelText(text: "plan my day", scale: 2)
                Spacer()
                Button("Close") {
                    ai.discardPlan()
                    close()
                }
                .keyboardShortcut(.cancelAction)
            }
            if ai.planning {
                Spacer()
                HStack { Spacer(); ProgressView(); Text("thinking about your day…").foregroundStyle(.secondary); Spacer() }
                Spacer()
            } else if let error = ai.planError {
                Text(error).foregroundStyle(.secondary)
                Button("Try again") { ai.planMyDay() }
                Spacer()
            } else if let plan = ai.plan {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if !plan.note.isEmpty {
                            Text(plan.note)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 8).fill(.tint.opacity(0.1)))
                        }
                        PixelSectionHeader(title: "order")
                        ForEach(Array(plan.order.enumerated()), id: \.offset) { i, item in
                            HStack(alignment: .top, spacing: 8) {
                                Text("\(i + 1)").font(.callout.monospacedDigit()).foregroundStyle(.tint).frame(width: 16)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title)
                                    if !item.reason.isEmpty {
                                        Text(item.reason).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        if !plan.blocks.isEmpty {
                            PixelSectionHeader(title: "focus blocks")
                            ForEach(Array(plan.blocks.enumerated()), id: \.offset) { _, b in
                                Label("\(b.start)–\(b.end)  \(b.label)", systemImage: "headphones").font(.callout)
                            }
                        }
                    }
                }
                HStack {
                    Button("Not now") {
                        ai.discardPlan()
                        close()
                    }
                    Spacer()
                    Button("Apply plan") {
                        ai.applyPlan()
                        close()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
                Text("applying reorders today's tasks and gives tasks in focus blocks a start time.")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial)
    }
}

/// Settings → Claude.
struct ClaudeSettingsSection: View {
    @Bindable var settings: AppSettings
    var ai: AIService
    @State private var keyInput = ""
    @State private var hasKey = KeychainService.has(.anthropicKey)

    var body: some View {
        Section("Claude (optional)") {
            if hasKey {
                HStack {
                    Label("API key saved in Keychain", systemImage: "key.fill").font(.callout)
                    Spacer()
                    Button("Remove", role: .destructive) {
                        ai.removeKey()
                        hasKey = false
                    }
                }
            } else {
                Text("Paste an Anthropic API key to turn on chat, plan my day, messy quick-add parsing and AI recaps. Stored in your Keychain.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    SecureField("sk-ant-…", text: $keyInput)
                    Button("Save") {
                        ai.saveKey(keyInput)
                        keyInput = ""
                        hasKey = KeychainService.has(.anthropicKey)
                    }
                    .disabled(keyInput.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            TextField("Model", text: $settings.aiModel)
            HStack {
                Text("Monthly budget warning")
                Spacer()
                TextField("USD", value: $settings.aiMonthlyBudget, format: .currency(code: "USD"))
                    .frame(width: 90)
                    .multilineTextAlignment(.trailing)
            }
            Text("Estimated this month: $\(String(format: "%.2f", ai.monthSpend))")
                .font(.caption).foregroundStyle(ai.overBudget ? .orange : .secondary)
            Toggle("Use Claude for messy quick-add text", isOn: $settings.aiParseFallback)
            Toggle("AI-written recaps", isOn: $settings.aiRecaps)
            Button("Edit personality prompt…") { AIService.openPersonalityFile() }
        }
    }
}
