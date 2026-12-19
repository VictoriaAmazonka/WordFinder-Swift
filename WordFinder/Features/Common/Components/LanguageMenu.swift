import SwiftUI

extension Language {
    /// Flag shown next to the language name (British: the English words use British spelling).
    var flag: String {
        switch self {
        case .english: "🇬🇧"
        case .ukrainian: "🇺🇦"
        }
    }
}

/// The word languages as menu items, with a checkmark on the current one. Used inside a `Menu`.
struct LanguageMenuItems: View {
    @Binding var selection: Language

    var body: some View {
        Picker(L10n.shellMeWordLanguage, selection: $selection) {
            ForEach(Language.allCases, id: \.self) { language in
                Text(verbatim: "\(language.flag)  \(L10n.language(language))")
                    .accessibilityLabel(L10n.language(language))
                    .tag(language)
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}

/// Round header button with the current word language's flag; opens the language menu. Sized like `IconCircleButton`.
struct LanguageFlagButton: View {
    @Binding var selection: Language

    var body: some View {
        Menu {
            LanguageMenuItems(selection: $selection)
        } label: {
            Text(verbatim: selection.flag)
                .font(.system(size: 22))
                .frame(width: Ink.Size.iconButton, height: Ink.Size.iconButton)
                .background(Ink.surface, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel(L10n.shellMeWordLanguage)
        .accessibilityValue(L10n.language(selection))
    }
}
