import SwiftUI

/// A row of equal option cards (difficulty, grid size). The ember outline slides to the chosen card;
/// locked options have a dashed gold outline and a gold lock that nudges when tapped.
struct SetupCardRow<Value: Hashable, Icon: View>: View {
    let options: [Value]
    let selection: Value
    let title: (Value) -> String
    let isLocked: (Value) -> Bool
    let nudge: (Value) -> Int
    /// Position of the row's first card in the screen's entrance.
    let entranceIndex: Int
    let onTap: (Value) -> Void
    /// Picture above the title; gets whether the card is selected and whether it is locked.
    @ViewBuilder let icon: (Value, _ isSelected: Bool, _ isLocked: Bool) -> Icon

    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(options.enumerated()), id: \.element) { index, option in
                card(option)
                    .dropIn(delay: Motion.setupEntranceDelay(index: entranceIndex + index))
                    .matchedGeometryEffect(id: option, in: namespace)
            }
        }
        .overlay { outline }
        .wfAnimation(Motion.setupCardSelect, value: selection)
    }

    /// One outline for the whole row, above the cards, so it slides over the neighbours.
    private var outline: some View {
        RoundedRectangle(cornerRadius: Ink.Radius.card, style: .continuous)
            .strokeBorder(Ink.ember, lineWidth: 2)
            .matchedGeometryEffect(id: selection, in: namespace, isSource: false)
            .dropIn(delay: Motion.setupEntranceDelay(index: entranceIndex + (options.firstIndex(of: selection) ?? 0)))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func card(_ option: Value) -> some View {
        let isSelected = option == selection
        let locked = isLocked(option)
        let shape = RoundedRectangle(cornerRadius: Ink.Radius.card, style: .continuous)
        return Button {
            onTap(option)
        } label: {
            VStack(spacing: 8) {
                icon(option, isSelected, locked)
                    .accessibilityHidden(true)
                Text(title(option))
                    .textStyle(.rowTitle)
                    .foregroundStyle(isSelected ? Ink.text : (locked ? Ink.gold : Ink.textSecondary))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background {
                shape.fill(isSelected ? Ink.emberBackground : (locked ? Ink.surfaceLocked : Ink.surface))
                if locked {
                    shape.strokeBorder(Ink.goldLockedBorder, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }
            .overlay(alignment: .topTrailing) {
                if locked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Ink.gold)
                        .lockNudge(nudge(option))
                        .padding(10)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.pressScale)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(locked ? Text(L10n.categoriesPremium) : Text(verbatim: ""))
    }
}

/// Difficulty picture: its symbol in a circle, alive while selected, over a 1–3 bar level meter.
struct DifficultyIcon: View {
    let difficulty: Complexity
    let isSelected: Bool
    let isLocked: Bool

    private var level: Int { difficulty.rawValue + 1 }
    private var tint: Color { isSelected ? Ink.ember : (isLocked ? Ink.goldDim : Ink.textMuted) }

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: difficulty.symbol)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(isSelected ? Ink.onEmber : tint)
                .setupIconIdle(difficulty, isActive: isSelected)
                .frame(width: 46, height: 46)
                .background(isSelected ? Ink.ember : Ink.surfaceRaised, in: Circle())
                .selectionPop(isSelected)
            HStack(spacing: 3) {
                ForEach(0..<Complexity.allCases.count, id: \.self) { bar in
                    Capsule()
                        .fill(bar < level ? tint : Ink.track)
                        .frame(width: 14, height: 4)
                }
            }
        }
    }
}

/// Grid picture: a small board of the real size. Choosing it traces a word through the tiles.
struct MiniGridIcon: View {
    let grid: GridSize
    let isSelected: Bool
    let isLocked: Bool

    @State private var isTraced = false

    private static let side: CGFloat = 46
    private static let gap: CGFloat = 2.5

    /// A connected path (row, column), as in the game: neighbours only, never diagonal.
    private static func path(_ grid: GridSize) -> [(row: Int, column: Int)] {
        switch grid {
        case .small: [(2, 0), (1, 0), (1, 1), (1, 2), (2, 2)]
        case .regular: [(3, 0), (3, 1), (2, 1), (1, 1), (1, 2), (1, 3), (2, 3)]
        case .large: [(4, 0), (4, 1), (3, 1), (2, 1), (2, 2), (2, 3), (3, 3), (3, 4), (2, 4)]
        }
    }

    var body: some View {
        let count = grid.side
        let cell = (Self.side - Self.gap * CGFloat(count - 1)) / CGFloat(count)
        let path = Self.path(grid)
        VStack(spacing: Self.gap) {
            ForEach(0..<count, id: \.self) { row in
                HStack(spacing: Self.gap) {
                    ForEach(0..<count, id: \.self) { column in
                        let step = path.firstIndex { $0.row == row && $0.column == column }
                        RoundedRectangle(cornerRadius: cell * 0.28, style: .continuous)
                            .fill(step != nil && isTraced ? Ink.ember : (isLocked ? Ink.goldLockedBorder : Ink.track))
                            .frame(width: cell, height: cell)
                            .wfAnimation(Motion.gridTrace(step: isTraced ? step ?? 0 : 0), value: isTraced)
                    }
                }
            }
        }
        .selectionPop(isSelected)
        .onAppear { isTraced = isSelected }
        .onChange(of: isSelected) { isTraced = isSelected }
    }
}
