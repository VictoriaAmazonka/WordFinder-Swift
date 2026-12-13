import SwiftUI

/// Nickname picker (Phase 6): opens by itself on the first rating visit, and from "Change" / Me → Nickname.
/// A field checked as you type (`NicknamePolicy`: length, characters, EN/UK profanity lists), three generated
/// ideas to tap, Save and Later. The functions filter again before a name reaches a public board.
struct NicknameSheet: View {
    let onDone: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.locale) private var locale

    @State private var text = ""
    @State private var ideas: [String] = []
    @State private var problem: NicknamePolicy.Problem?
    @State private var errorText: String?
    @State private var isSaving = false
    @FocusState private var isFocused: Bool

    private var cleaned: String { NicknamePolicy.clean(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.nicknameTitle)
                .textStyle(.title)
                .foregroundStyle(Ink.text)
                .accessibilityAddTraits(.isHeader)
            Text(L10n.nicknameText)
                .textStyle(.callout)
                .foregroundStyle(Ink.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

            field
                .padding(.top, 18)
            helper
                .padding(.top, 8)
                .padding(.horizontal, 4)

            ideasRow
                .padding(.top, 16)

            Button(L10n.nicknameSave, action: save)
                .buttonStyle(.primary(systemImage: isSaving ? nil : "checkmark"))
                .disabled(cleaned.isEmpty || problem != nil || isSaving)
                .padding(.top, 20)
            Button(L10n.nicknameLater) {
                app.feedback.tap()
                onDone()
            }
            .buttonStyle(GhostButtonStyle(textStyle: .calloutStrong))
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
        }
        .padding(.bottom, 8)
        .onAppear {
            text = app.leaderboard.nickname ?? ""
            shuffle()
        }
        .onChange(of: text) {
            errorText = nil
            problem = cleaned.isEmpty ? nil : app.leaderboard.policy.problem(cleaned)
        }
    }

    private var field: some View {
        TextField(L10n.nicknamePlaceholder, text: $text)
            .textStyle(.field)
            .foregroundStyle(Ink.text)
            .tint(Ink.ember)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused($isFocused)
            .onSubmit(save)
            .padding(.horizontal, 16)
            .frame(height: Ink.Size.button)
            .background(Ink.surfaceRaised, in: RoundedRectangle(cornerRadius: Ink.Radius.button, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Ink.Radius.button, style: .continuous)
                    .strokeBorder(problem == nil ? (isFocused ? Ink.ember : Ink.border) : Ink.ember, lineWidth: 1.5)
            }
    }

    private var helper: some View {
        let message = errorText ?? problem.map(L10n.nicknameProblem) ?? L10n.nicknameRule
        let isWarning = errorText != nil || problem != nil
        return Text(message)
            .textStyle(.caption)
            .foregroundStyle(isWarning ? Ink.emberSoft : Ink.textMuted)
            .contentTransition(.opacity)
            .wfAnimation(Motion.fade, value: message)
            .accessibilityAddTraits(isWarning ? .updatesFrequently : [])
    }

    private var ideasRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.nicknameIdeas)
                    .textStyle(.groupLabel)
                    .foregroundStyle(Ink.textMuted)
                Spacer()
                IconCircleButton(systemImage: "shuffle", accessibilityLabel: L10n.nicknameMoreIdeas,
                                 size: 36, iconSize: 15, fill: Ink.surfaceRaised) {
                    app.feedback.tap()
                    shuffle()
                }
            }
            ChipFlowLayout(spacing: 8) {
                ForEach(ideas, id: \.self) { idea in
                    Button {
                        app.feedback.select()
                        text = idea
                    } label: {
                        Chip(idea, style: idea == cleaned ? .streak : .muted)
                            .frame(minHeight: Ink.Size.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressScale)
                    .wfTransition(.scale(scale: 0.85).combined(with: .opacity))
                }
            }
            .wfAnimation(Motion.leaderboardRow, value: ideas)
        }
    }

    private func shuffle() {
        var rng = SystemRandomNumberGenerator()
        let ukrainian = locale.language.languageCode?.identifier == "uk" || app.settings.language == .ukrainian
        ideas = app.leaderboard.policy.suggestions(ukrainianNames: ukrainian, using: &rng)
    }

    private func save() {
        guard !isSaving, !cleaned.isEmpty else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                if let found = try await app.leaderboard.saveNickname(text) {
                    problem = found
                    app.feedback.fail()
                } else {
                    app.feedback.success()
                    onDone()
                }
            } catch {
                errorText = L10n.nicknameSaveFailed
                app.feedback.fail()
            }
        }
    }
}
