import SwiftUI

/// Custom tab bar from the mockups: 83 pt including the home-indicator area, `tabBar` background,
/// 1 pt `separator` top border, four equal items (24 pt icon, 4 pt gap, 12 pt label);
/// active item ember, inactive muted.
struct WFTabBar: View {
    @Binding var selection: AppTab
    var onReselect: (AppTab) -> Void = { _ in }

    @Environment(AppModel.self) private var app
    /// Phones without a home indicator have no area below the bar for the labels to extend into.
    @State private var hasHomeIndicator = true

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                item(tab)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.large) // fixed height, like a system tab bar
        .padding(.top, 11)
        .frame(height: hasHomeIndicator ? 49 : 60, alignment: .top)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: Bool.self) { $0.safeAreaInsets.bottom > 0 } action: { hasHomeIndicator = $0 }
        .background {
            Ink.tabBar.ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            Ink.separator.frame(height: 1)
        }
    }

    private func item(_ tab: AppTab) -> some View {
        let isSelected = selection == tab
        return Button {
            if isSelected {
                onReselect(tab)
            } else {
                app.feedback.tap()
                selection = tab
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 20, weight: .medium))
                    .frame(width: 24, height: 24)
                Text(tab.title)
                    .textStyle(.tabLabel)
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? Ink.ember : Ink.textMuted)
            .frame(maxWidth: .infinity, minHeight: Ink.Size.minTouch, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(tab.title))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

extension AppTab {
    var title: String {
        switch self {
        case .play: L10n.shellTabPlay
        case .daily: L10n.shellTabDaily
        case .words: L10n.shellTabWords
        case .me: L10n.shellTabMe
        }
    }

    /// SF Symbols for the mockup's stroke icons (house, calendar, book, person).
    var systemImage: String {
        switch self {
        case .play: "house"
        case .daily: "calendar"
        case .words: "book.closed"
        case .me: "person"
        }
    }
}
