import SwiftUI

/// Every token and component of the "Ink & Ember" design system, for visual checks in previews.
/// Strings here are preview-only sample text (not shipped UI).
struct DesignSystemGallery: View {
    @State private var difficulty = "Medium"
    @State private var language = "EN"
    @State private var sounds = true
    @State private var haptics = false
    @State private var shakes: CGFloat = 0
    @State private var showSheet = false

    private let swatches: [(String, Color)] = [
        ("background", Ink.background), ("surface", Ink.surface), ("surfaceRaised", Ink.surfaceRaised),
        ("surfaceHero", Ink.surfaceHero), ("surfaceLocked", Ink.surfaceLocked), ("tabBar", Ink.tabBar),
        ("separator", Ink.separator), ("border", Ink.border), ("track", Ink.track), ("borderStrong", Ink.borderStrong),
        ("tileShadow", Ink.tileShadow), ("text", Ink.text), ("textMuted", Ink.textMuted),
        ("textSecondary", Ink.textSecondary), ("textSubtle", Ink.textSubtle), ("textDisabled", Ink.textDisabled),
        ("ember", Ink.ember), ("onEmber", Ink.onEmber), ("emberSoft", Ink.emberSoft), ("emberBackground", Ink.emberBackground),
        ("teal", Ink.teal), ("tealBackground", Ink.tealBackground), ("tealPressed", Ink.tealPressed),
        ("gold", Ink.gold), ("onGold", Ink.onGold), ("goldCard", Ink.goldCard), ("goldBorder", Ink.goldBorder),
        ("goldInset", Ink.goldInset), ("goldMuted", Ink.goldMuted), ("goldDim", Ink.goldDim), ("goldLockedBorder", Ink.goldLockedBorder),
        ("success", Ink.success), ("successBackground", Ink.successBackground), ("onSuccess", Ink.onSuccess),
        ("share.ember", Ink.Share.ember), ("share.solved", Ink.Share.solved), ("share.hinted", Ink.Share.hinted),
        ("share.empty", Ink.Share.empty), ("share.textMuted", Ink.Share.textMuted),
    ]

    private let typeStyles: [(String, TypeStyle)] = [
        ("logo", .logo), ("screenTitle", .screenTitle), ("title", .title), ("hero", .hero),
        ("paywallTitle", .paywallTitle), ("statLarge", .statLarge), ("stat", .stat), ("cardTitle", .cardTitle),
        ("listWord", .listWord), ("clue", .clue), ("buttonLarge", .buttonLarge), ("section", .section),
        ("sectionSmall", .sectionSmall), ("groupLabel", .groupLabel), ("overline", .overline), ("chipLabel", .chipLabel),
        ("rowTitle", .rowTitle), ("body", .body), ("callout", .callout), ("calloutStrong", .calloutStrong),
        ("footnote", .footnote), ("caption", .caption), ("tabLabel", .tabLabel),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                group("Fonts") {
                    Text(verbatim: "Unbounded registered: \(Typography.isAvailable(.unbounded)) · Manrope: \(Typography.isAvailable(.manrope))")
                        .textStyle(.caption).foregroundStyle(Ink.textMuted)
                }

                group("Colors") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                        ForEach(swatches, id: \.0) { name, color in
                            VStack(alignment: .leading, spacing: 4) {
                                RoundedRectangle(cornerRadius: 10).fill(color).frame(height: 40)
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.border))
                                Text(verbatim: name).textStyle(.caption).foregroundStyle(Ink.textMuted)
                            }
                        }
                    }
                }

                group("Type") {
                    Text(verbatim: "WordFinder").textStyle(.logo)
                    Text(verbatim: "14").textStyle(.scoreHuge)
                    ForEach(typeStyles, id: \.0) { name, style in
                        Text(verbatim: "\(name) · Слово").textStyle(style)
                    }
                }

                group("Buttons") {
                    Button(String("Play today's challenge")) {}.buttonStyle(.primary(systemImage: "play.fill"))
                    Button(String("Unlock forever · $2.99")) {}.buttonStyle(.premium)
                    Button {} label: {
                        VStack(spacing: 0) {
                            Text(verbatim: "Unlock Premium · $2.99")
                            Text(verbatim: "One time. No subscription.").textStyle(.captionStrong).opacity(0.75)
                        }
                    }
                    .buttonStyle(PremiumButtonStyle(size: .huge, textStyle: .buttonHuge))
                    Button(String("Watch a short video to refill hints")) {}.buttonStyle(.secondary(systemImage: "play.rectangle"))
                    HStack(spacing: 10) {
                        IconCircleButton(systemImage: "arrow.uturn.backward", accessibilityLabel: "Clear",
                                         size: 56, iconSize: 22, shape: .rounded(18)) {}
                        Button {} label: {
                            HStack(spacing: 8) { Text(verbatim: "Hint"); Chip("1", style: .count) }
                        }
                        .buttonStyle(.hint)
                        Button(String("Skip")) {}.buttonStyle(.outline(trailingSystemImage: "chevron.forward.2"))
                    }
                    HStack(spacing: 10) {
                        Button(String("Share")) {}
                            .buttonStyle(SecondaryButtonStyle(systemImage: "square.and.arrow.up", size: .large, fill: Ink.surface, textStyle: .button, fullWidth: false))
                            .frame(width: 120)
                        Button(String("Play again")) {}.buttonStyle(.primary(size: .large))
                    }
                    Button(String("Keep trying without a hint")) {}.buttonStyle(.ghost)
                    Button(String("Disabled")) {}.buttonStyle(.primary).disabled(true)
                    HStack {
                        IconCircleButton(systemImage: "xmark", accessibilityLabel: "Close") {}
                        IconCircleButton(systemImage: "gearshape", accessibilityLabel: "Settings") {}
                    }
                }

                group("Chips") {
                    FlowRow {
                        Chip("7", systemImage: "flame", style: .streak)
                        Chip("−5 s", style: .penalty)
                        Chip("−5 s", style: .hint)
                        Chip("Professions · Medium", style: .category)
                        Chip("New best", systemImage: "star.fill", style: .newBest)
                        Chip("LINGUIST", style: .success)
                        Chip("GLACIER", style: .missed)
                        Chip("+9 more", style: .muted)
                        Chip("Look it up", style: .action)
                        Chip("Premium", systemImage: "lock", style: .premiumLock)
                        Chip("Pro", systemImage: "lock.fill", style: .pro)
                        Chip("4", systemImage: "star.fill", style: .score)
                    }
                }

                group("Tiles") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                        LetterTile(letter: "L", state: .idle)
                        LetterTile(letter: "I", state: .selected)
                        LetterTile(letter: "N", state: .current)
                        LetterTile(letter: "G", state: .hint)
                        LetterTile(letter: "U", state: .solved)
                        LetterTile(letter: "S", state: .disabled)
                        LetterTile(letter: "Ї", state: .idle)
                    }
                    .frame(width: 332)
                    HStack(spacing: 6) {
                        AnswerSlot(letter: "L", state: .filled)
                        AnswerSlot(letter: "I", state: .filled)
                        AnswerSlot(letter: "N", state: .solved)
                        AnswerSlot()
                        AnswerSlot()
                    }
                    .shake(shakes)
                    Button(String("Shake")) { withAnimation(Motion.shake) { shakes += 1 } }.buttonStyle(.textLink)
                }

                group("Progress") {
                    ProgressTrack(value: 0.71, fill: Ink.gold)
                    ProgressTrack(value: 0.85, fill: Ink.ember, track: Ink.surfaceRaised, height: 6)
                    SegmentedProgress(completed: 2)
                }

                group("Pickers & settings") {
                    SegmentedPicker(options: ["Easy", "Medium", "Hard"], selection: $difficulty,
                                    title: { $0 }, isLocked: { $0 == "Hard" }, onLockedTap: { _ in })
                    SegmentedPicker(options: ["EN", "UA"], selection: $language, size: .compact)
                    SettingsGroup {
                        SettingsValueRow(title: "Word language", value: "English", showsSeparator: false) {}
                        SettingsValueRow(title: "Theme & tiles", value: "Ink") {}
                        SettingsToggleRow(title: "Sounds", isOn: $sounds)
                        SettingsToggleRow(title: "Haptics", isOn: $haptics)
                    }
                }

                group("Cards & headers") {
                    SectionHeader(title: "Quick play", trailing: "Categories & difficulty") {}
                    SectionHeader(title: "Category", style: .group, trailing: "5 of 30 free")
                    SectionHeader(title: "Words this round", style: .small)
                    Card(style: .hero) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(verbatim: "Daily challenge · #312").textStyle(.overline).foregroundStyle(Ink.emberSoft)
                            Text(verbatim: "5 words.\nSame for everyone.").textStyle(.hero)
                            Text(verbatim: "New puzzle in 6 h 12 min").textStyle(.callout).foregroundStyle(Ink.textMuted)
                        }
                    }
                    Card { Text(verbatim: "142 / 200 free words").textStyle(.calloutStrong) }
                    Card(style: .premium) {
                        Text(verbatim: "WordFinder Premium").textStyle(.overline).foregroundStyle(Ink.gold)
                    }
                    HStack(spacing: 8) {
                        Card(style: .selected) { Text(verbatim: "Professions").textStyle(.rowTitle) }
                        Card(style: .locked) { Text(verbatim: "Space").textStyle(.rowTitle).foregroundStyle(Ink.textSecondary) }
                    }
                    Card(style: .emberSoft) { Text(verbatim: "Review 11 missed words").textStyle(.calloutStrong) }
                    HStack(spacing: 10) {
                        StatTile(value: "21 s", caption: "avg per word")
                        StatTile(value: "3", caption: "hints used", valueColor: Ink.teal)
                        StatTile(value: "9 ★★★", caption: "no-hint words", valueColor: Ink.success)
                    }
                    HStack(spacing: 8) {
                        StatTile(value: "7", caption: "2 min", size: .compact)
                        StatTile(value: "14", caption: "5 min", valueColor: Ink.gold, size: .compact)
                        StatTile(value: "26", caption: "10 min", size: .compact)
                    }
                    Button(String("Show bottom sheet")) { showSheet = true }.buttonStyle(.secondary)
                }
            }
            .padding(Ink.Space.screen)
        }
        .foregroundStyle(Ink.text)
        .background(Ink.background)
        .wfSheet(isPresented: $showSheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: "No hints left").textStyle(.title)
                Text(verbatim: "You used today's 5 free hints.").textStyle(.callout).foregroundStyle(Ink.textMuted)
                Button(String("Keep trying without a hint")) { showSheet = false }.buttonStyle(.ghost)
            }
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: title).textStyle(.groupLabel).foregroundStyle(Ink.textMuted)
            content()
        }
    }
}

/// Simple wrapping row for the gallery.
private struct FlowRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width.isFinite ? width : x, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

#Preview("Design system") {
    DesignSystemGallery()
}
