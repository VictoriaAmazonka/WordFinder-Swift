import SwiftUI
import UIKit

/// Tab bar look from the mockups: `tabBar` background, 1 pt `separator` top border,
/// ember selected item (label 11/800), muted items (label 11/700).
/// Call once before the root `TabView` appears (e.g. in its `init` or `.onAppear`).
@MainActor
enum TabBarAppearance {
    static func apply() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(Ink.tabBar)
        appearance.shadowColor = UIColor(Ink.separator)

        let normalFont = Typography.uiFont(.manrope, size: 11, weight: .bold)
        let selectedFont = Typography.uiFont(.manrope, size: 11, weight: .heavy)
        for layout in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance] {
            layout.normal.iconColor = UIColor(Ink.textMuted)
            layout.normal.titleTextAttributes = [.foregroundColor: UIColor(Ink.textMuted), .font: normalFont]
            layout.selected.iconColor = UIColor(Ink.ember)
            layout.selected.titleTextAttributes = [.foregroundColor: UIColor(Ink.ember), .font: selectedFont]
        }
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }
}
