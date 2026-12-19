import SwiftUI

/// Categories & difficulty (Categories.dc.html, with icon cards): difficulty and grid cards, the category grid and
/// "Start · <category>, <difficulty>, <grid>". The choice is stored in `AppSettings.gameSetup` and
/// applies to every Quick play game. Categories toggle, so several can be mixed; with none chosen
/// "All words" is selected, and tapping it clears the others. Premium options (Hard, 4×4, 6×6, all but the 5 free categories)
/// are gold with a lock; tapping one opens the paywall through `PaywallTriggers.lockedContent(_:)`.
///
/// Free players see "All words", the 5 free categories, 3 locked ones and a "+N more with Premium"
/// tile (10 tiles, as in the mockup); Premium players see every category.
struct CategoriesView: View {
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var summaries: [CategorySummary] = []
    @State private var freeCategoryIds: Set<Int> = []
    @State private var allWordsLeft = 0
    /// Lock nudges, per tapped locked option.
    @State private var nudges: [String: Int] = [:]

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Two columns on phones (mockup), three on iPad.
    private var columnCount: Int { horizontalSizeClass == .regular ? 3 : 2 }
    /// Locked categories shown before the "+N more" tile: full rows (mockup: 3 + more, 10 tiles in all; iPad 12).
    private var lockedPreviewCount: Int { columnCount == 3 ? 5 : 3 }

    private var locks: SetupLocks { SetupLocks(isPro: app.store.isPro, freeCategoryIds: freeCategoryIds) }
    /// The stored choice with anything that is locked again put back to the standard one.
    private var setup: GameSetup { locks.effective(app.settings.gameSetup) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                    .avoidsWindowControls()

                groupLabel(L10n.categoriesDifficulty)
                    .padding(.top, 20)
                    .padding(.bottom, 8)
                difficultyPicker

                groupLabel(L10n.categoriesGrid)
                    .padding(.top, 18)
                    .padding(.bottom, 8)
                gridPicker

                HStack(alignment: .firstTextBaseline) {
                    groupLabel(L10n.categoriesCategory)
                    Spacer(minLength: 8)
                    if !app.store.isPro, !summaries.isEmpty {
                        Text(L10n.categoriesFreeCount(freeCategoryIds.count, summaries.count))
                            .textStyle(.footnoteRegular)
                            .foregroundStyle(Ink.textMuted)
                    }
                }
                .padding(.top, 20)
                .padding(.bottom, 8)

                categoryGrid
            }
            .padding(.horizontal, Ink.Space.screen)
            .padding(.top, 11)
            .padding(.bottom, 16)
            .pageWidth()
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Ink.background)
        .safeAreaInset(edge: .bottom, spacing: 0) { startButton }
        .onAppear(perform: refresh)
        .onChange(of: app.store.isPro) { refresh() }
        .onChange(of: app.settings.language) { refresh() }
        .onChange(of: app.remoteContent.contentRevision) { refresh() }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            IconCircleButton(systemImage: "chevron.left", accessibilityLabel: L10n.back,
                             iconWeight: .bold) {
                router.pop()
            }
            Text(L10n.categoriesTitle)
                .textStyle(.title)
                .foregroundStyle(Ink.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(height: 44)
    }

    private func groupLabel(_ text: String) -> some View {
        Text(text)
            .textStyle(.groupLabel)
            .foregroundStyle(Ink.textMuted)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Pickers

    private var difficultyPicker: some View {
        SetupCardRow(
            options: Complexity.allCases,
            selection: setup.difficulty,
            title: { L10n.gameComplexity($0) },
            isLocked: { locks.isLocked($0) },
            nudge: { nudges["d\($0.rawValue)", default: 0] },
            entranceIndex: 0,
            onTap: { difficulty in
                if locks.isLocked(difficulty) {
                    lockedTap(.difficulty(difficulty), nudgeKey: "d\(difficulty.rawValue)")
                } else {
                    choose(difficulty: difficulty)
                }
            },
            icon: { DifficultyIcon(difficulty: $0, isSelected: $1, isLocked: $2) })
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.categoriesDifficulty)
    }

    private var gridPicker: some View {
        SetupCardRow(
            options: GridSize.allCases,
            selection: setup.grid,
            title: { L10n.gridLabel($0) },
            isLocked: { locks.isLocked($0) },
            nudge: { nudges["g\($0.rawValue)", default: 0] },
            entranceIndex: 3,
            onTap: { grid in
                if locks.isLocked(grid) {
                    lockedTap(.grid(grid), nudgeKey: "g\(grid.rawValue)")
                } else {
                    choose(grid: grid)
                }
            },
            icon: { MiniGridIcon(grid: $0, isSelected: $1, isLocked: $2) })
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.categoriesGridSize)
    }

    // MARK: - Categories

    private enum Item: Identifiable {
        case all
        case category(CategorySummary, isLocked: Bool)
        case more(Int)

        var id: String {
            switch self {
            case .all: "all"
            case .category(let summary, _): "c\(summary.id)"
            case .more: "more"
            }
        }
    }

    private var items: [Item] {
        let isPro = app.store.isPro
        var items: [Item] = [.all]
        let open = summaries.filter { isPro || freeCategoryIds.contains($0.id) }
        items += open.map { .category($0, isLocked: false) }
        guard !isPro else { return items }
        let locked = summaries.filter { !freeCategoryIds.contains($0.id) }
        items += locked.prefix(lockedPreviewCount).map { .category($0, isLocked: true) }
        let hidden = locked.count - lockedPreviewCount
        if hidden > 0 { items.append(.more(hidden)) }
        return items
    }

    private var categoryGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columnCount), spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let position = 6 + index
                tile(item)
                    .dropIn(delay: Motion.setupEntranceDelay(index: position),
                            enabled: position < Motion.setupEntranceLimit)
            }
        }
        .wfAnimation(Motion.categorySelect, value: setup)
    }

    @ViewBuilder
    private func tile(_ item: Item) -> some View {
        switch item {
        case .all:
            CategoryTile(title: L10n.categoriesAllWords, caption: L10n.categoriesAllWordsCaption(allWordsLeft),
                         symbol: CategoryIcon.allWords, style: setup.categoryIds.isEmpty ? .selected : .open) {
                chooseAllWords()
            }
        case .category(let summary, isLocked: true):
            CategoryTile(title: summary.name, caption: L10n.categoriesWords(summary.total),
                         symbol: CategoryIcon.symbol(for: summary.id), style: .locked,
                         nudge: nudges[item.id, default: 0]) {
                lockedTap(.category(summary.id), nudgeKey: item.id)
            }
        case .category(let summary, isLocked: false):
            CategoryTile(title: summary.name, caption: L10n.categoriesFound(summary.found, summary.available),
                         symbol: CategoryIcon.symbol(for: summary.id),
                         style: setup.categoryIds.contains(summary.id) ? .selected : .open,
                         progress: summary.available > 0 ? Double(summary.found) / Double(summary.available) : 0) {
                toggle(categoryId: summary.id)
            }
        case .more(let count):
            CategoryTile(title: L10n.categoriesMore(count), caption: L10n.categoriesMoreCaption,
                         symbol: CategoryIcon.more, style: .premium) {
                lockedTap(.category(nil))
            }
        }
    }

    // MARK: - Start

    private var startLabel: String {
        let chosen = summaries.filter { setup.categoryIds.contains($0.id) }
        let category = switch chosen.count {
        case 0: L10n.categoriesAllWords
        case 1: chosen[0].name
        default: L10n.categoriesCount(chosen.count)
        }
        return L10n.categoriesStart(category: category, difficulty: L10n.gameComplexity(setup.difficulty),
                                    grid: L10n.gridLabel(setup.grid))
    }

    private var startButton: some View {
        Button {
            router.startGame(app.settings.lastMode)
        } label: {
            Text(startLabel)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .contentTransition(reduceMotion ? .opacity : .interpolate)
                .wfAnimation(Motion.categoryStartLabel, value: startLabel)
        }
        .buttonStyle(.primary(systemImage: "play.fill", size: .large))
        .padding(.horizontal, Ink.Space.screen)
        .padding(.top, 8)
        .padding(.bottom, 2)
        .pageWidth()
        .background(Ink.background)
    }

    // MARK: - Actions

    private func choose(difficulty: Complexity) {
        guard difficulty != setup.difficulty else { return }
        app.settings.gameSetup = with { $0.difficulty = difficulty }
    }

    private func choose(grid: GridSize) {
        guard grid != setup.grid else { return }
        app.settings.gameSetup = with { $0.grid = grid }
    }

    private func chooseAllWords() {
        guard !setup.categoryIds.isEmpty else { return }
        app.settings.gameSetup = with { $0.categoryIds = [] }
    }

    /// Adds or removes one category; removing the last one goes back to "All words".
    private func toggle(categoryId: Int) {
        app.settings.gameSetup = with { $0.categoryIds.formSymmetricDifference([categoryId]) }
    }

    /// The current (effective) setup with one change, so a stale locked option is not written back.
    private func with(_ change: (inout GameSetup) -> Void) -> GameSetup {
        var result = setup
        change(&result)
        return result
    }

    private func lockedTap(_ option: LockedOption, nudgeKey: String? = nil) {
        if let nudgeKey { nudges[nudgeKey, default: 0] += 1 }
        app.analytics.track(.lockedOptionTapped(option))
        guard let source = app.paywallTriggers.lockedContent(option.paywallSource) else { return }
        router.showPaywall(source: source)
    }

    private func refresh() {
        guard let repository = app.repository else { return }
        let isPro = app.store.isPro
        freeCategoryIds = repository.freeCategoryIds()
        summaries = repository.categorySummaries(includePro: isPro)
        allWordsLeft = repository.countNotAnswered(includePro: isPro)
    }
}

// MARK: - Category tile

/// 68 pt tile, radius 16: icon badge, title, caption and (open categories) a thin progress bar. Open: `surface`, 15/700 title, 12 muted caption. Selected: ember background
/// with a 2 pt ember outline and soft-ember caption. Locked: `surfaceLocked`, dashed gold outline, gold lock.
/// Premium ("+N more"): gold card.
private struct CategoryTile: View {
    enum Style { case open, selected, locked, premium }

    let title: String
    let caption: String
    let symbol: String
    let style: Style
    /// Share of the category's words already found, 0...1; `nil` hides the bar.
    var progress: Double?
    var nudge = 0
    let action: () -> Void

    @State private var shownProgress = 0.0

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                badge
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .textStyle(.rowTitle)
                        .foregroundStyle(titleColor)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                    Text(caption)
                        .textStyle(.caption)
                        .foregroundStyle(captionColor)
                        .lineLimit(progress == nil ? 2 : 1)
                        .minimumScaleFactor(0.8)
                    if progress != nil { progressBar }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 68, maxHeight: .infinity, alignment: .leading)
            .background(background)
            .contentShape(RoundedRectangle(cornerRadius: Ink.Radius.row, style: .continuous))
        }
        .buttonStyle(.pressScale)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(style == .selected ? .isSelected : [])
        .accessibilityHint(style == .locked || style == .premium ? Text(L10n.categoriesPremium) : Text(verbatim: ""))
    }

    private var badge: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(badgeColors.icon)
            .frame(width: 40, height: 40)
            .background(badgeColors.fill, in: RoundedRectangle(cornerRadius: Ink.Radius.tileSmall, style: .continuous))
            .selectionPop(style == .selected)
            .overlay(alignment: .bottomTrailing) {
                if style == .locked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Ink.gold)
                        .lockNudge(nudge)
                        .frame(width: 18, height: 18)
                        .background(Ink.goldInset, in: Circle())
                        .offset(x: 5, y: 5)
                }
            }
            .accessibilityHidden(true)
    }

    private var badgeColors: (icon: Color, fill: Color) {
        switch style {
        case .open: (Ink.textSecondary, Ink.surfaceRaised)
        case .selected: (Ink.onEmber, Ink.ember)
        case .locked: (Ink.goldDim, Ink.surfaceRaised)
        case .premium: (Ink.onGold, Ink.gold)
        }
    }

    private var progressBar: some View {
        Capsule()
            .fill(Ink.track)
            .frame(height: 3)
            .overlay {
                Capsule()
                    .fill(Ink.ember)
                    .scaleEffect(x: shownProgress, anchor: .leading)
            }
            .clipShape(Capsule())
            .padding(.top, 2)
            .wfAnimation(Motion.categoryProgress, value: shownProgress)
            .onAppear { shownProgress = progress ?? 0 }
            .onChange(of: progress) { shownProgress = progress ?? 0 }
            .accessibilityHidden(true)
    }

    private var titleColor: Color {
        switch style {
        case .open, .selected: Ink.text
        case .locked: Ink.textSecondary
        case .premium: Ink.gold
        }
    }

    private var captionColor: Color {
        switch style {
        case .open: Ink.textMuted
        case .selected: Ink.emberSoft
        case .locked: Ink.goldDim
        case .premium: Ink.goldMuted
        }
    }

    @ViewBuilder
    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: Ink.Radius.row, style: .continuous)
        switch style {
        case .open:
            shape.fill(Ink.surface)
        case .selected:
            shape.fill(Ink.emberBackground)
                .overlay(shape.strokeBorder(Ink.ember, lineWidth: 2))
        case .locked:
            shape.fill(Ink.surfaceLocked)
                .overlay(shape.strokeBorder(Ink.goldLockedBorder, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        case .premium:
            shape.fill(Ink.goldCard)
                .overlay(shape.strokeBorder(Ink.goldBorder, lineWidth: 1))
        }
    }
}
