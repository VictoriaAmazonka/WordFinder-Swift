import SwiftUI
import UIKit

/// My words (Vocabulary.dc.html, Phase 9, learning mode): found / no hints / to review counts, the review
/// card (missed words come back sooner), search and every word the player found or missed, with its clue,
/// stars, translation (EN ↔ UA) and "Look it up" (the system dictionary).
struct WordsView: View {
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router

    /// The list's language (EN/UA in the header). Starts at the word language; switching it here only changes
    /// the list, until a review starts in it.
    @State private var language: Language?
    @State private var words: [MyWord] = []
    @State private var counts = MyWordCounts()
    @State private var query = ""
    @State private var lookUp: LookUpTerm?
    @FocusState private var isSearchFocused: Bool

    private var shownLanguage: Language { language ?? app.settings.language }

    var body: some View {
        let filtered = words.filter { $0.matches(query) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                stats
                    .padding(.top, 16)
                if counts.toReview > 0 {
                    reviewCard
                        .padding(.top, 12)
                        .wfTransition(.opacity)
                }
                if words.isEmpty {
                    emptyCard
                        .padding(.top, 16)
                } else {
                    searchField
                        .padding(.top, 16)
                    if filtered.isEmpty {
                        Text(L10n.wordsNoMatches(query))
                            .textStyle(.callout)
                            .foregroundStyle(Ink.textMuted)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 24)
                    }
                    ForEach(filtered) { word in
                        WordRow(word: word, otherCode: code(other(shownLanguage))) {
                            app.feedback.tap()
                            app.analytics.track(.wordLookedUp(language: shownLanguage))
                            lookUp = LookUpTerm(term: word.word.lowercased())
                        }
                        .padding(.top, 8)
                    }
                }
            }
            .padding(.horizontal, Ink.Space.screen)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.immediately)
        .scrollBounceBehavior(.basedOnSize)
        .background(Ink.background)
        .wfAnimation(Motion.fade, value: counts)
        .onAppear(perform: refresh)
        .onChange(of: router.tab) { _, tab in if tab == .words { refresh() } }
        .onChange(of: language) { refresh() }
        .onChange(of: app.settings.language) { refresh() }
        .onChange(of: app.store.isPro) { refresh() }
        .onChange(of: app.sync.revision) { refresh() }
        .onChange(of: app.remoteContent.contentRevision) { refresh() }
        .sheet(item: $lookUp) { item in
            DictionaryView(term: item.term)
                .ignoresSafeArea()
        }
    }

    // MARK: - Sections

    private var header: some View {
        HStack {
            Text(L10n.shellWordsTitle)
                .textStyle(.screenTitle)
                .foregroundStyle(Ink.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            SegmentedPicker(options: Language.allCases,
                            selection: Binding(get: { shownLanguage }, set: { value in
                                app.feedback.tap()
                                language = value
                            }),
                            size: .compact,
                            title: code)
                .accessibilityLabel(L10n.wordsLanguage)
        }
        .frame(minHeight: 44)
    }

    private var stats: some View {
        HStack(spacing: 8) {
            StatTile(value: "\(counts.found)", caption: L10n.wordsFound, size: .compact)
            StatTile(value: "\(counts.noHints)", caption: L10n.wordsNoHints, valueColor: Ink.success, size: .compact)
            StatTile(value: "\(counts.toReview)", caption: L10n.wordsToReview, valueColor: Ink.emberSoft, size: .compact)
        }
    }

    private var reviewCard: some View {
        Button(action: startReview) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Ink.ember)
                    .frame(width: 22, height: 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(L10n.wordsReviewMissed(counts.toReview))
                        .textStyle(.calloutHeavy)
                        .foregroundStyle(Ink.text)
                    Text(L10n.wordsReviewNote)
                        .textStyle(.footnoteRegular)
                        .foregroundStyle(Ink.emberSoft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Ink.ember)
                    .accessibilityHidden(true)
            }
            .padding(CardStyle.emberSoft.padding)
            .cardBackground(.emberSoft)
        }
        .buttonStyle(.pressScale)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Ink.textMuted)
                .accessibilityHidden(true)
            TextField("", text: $query, prompt: Text(L10n.wordsSearch).foregroundStyle(Ink.textMuted))
                .textStyle(.body)
                .foregroundStyle(Ink.text)
                .tint(Ink.ember)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($isSearchFocused)
                .accessibilityLabel(L10n.wordsSearch)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Ink.textMuted)
                        .frame(width: Ink.Size.minTouch, height: Ink.Size.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -12)
                .accessibilityLabel(L10n.close)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .background(Ink.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { isSearchFocused = true }
    }

    private var emptyCard: some View {
        Card(style: .section) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.wordsEmptyTitle)
                        .textStyle(.cardTitle)
                        .foregroundStyle(Ink.text)
                    Text(L10n.wordsEmptyText)
                        .textStyle(.callout)
                        .foregroundStyle(Ink.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(L10n.wordsEmptyPlay) {
                    app.feedback.tap()
                    router.tab = .play
                }
                .buttonStyle(.primary)
            }
        }
    }

    // MARK: - Actions

    /// Starts a review game in the list's language (which becomes the word language, as on Me).
    private func startReview() {
        app.feedback.tap()
        if shownLanguage != app.settings.language { app.settings.language = shownLanguage }
        app.analytics.track(.reviewStarted(count: counts.toReview))
        router.startGame(.review)
    }

    private func refresh() {
        guard let repository = app.repository else { return }
        words = repository.myWords(language: shownLanguage)
        counts = repository.myWordCounts(language: shownLanguage, includePro: app.store.isPro)
    }

    // MARK: - Helpers

    private func other(_ language: Language) -> Language {
        language == .english ? .ukrainian : .english
    }

    private func code(_ language: Language) -> String {
        language == .english ? L10n.wordsCodeEnglish : L10n.wordsCodeUkrainian
    }
}

/// One word on My words: the word and its stars (or "Missed"), the clue, and for found words the
/// translation and "Look it up".
private struct WordRow: View {
    let word: MyWord
    /// Code of the translation's language ("UA" on the English list).
    let otherCode: String
    let onLookUp: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(word.word.uppercased())
                    .textStyle(.listWord)
                    .foregroundStyle(word.isMissed ? Ink.emberSoft : Ink.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                status
            }
            Text(word.clue)
                .textStyle(.callout)
                .foregroundStyle(Ink.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            if !word.isMissed {
                HStack(spacing: 8) {
                    if let translation = word.translation {
                        Text(L10n.wordsTranslation(code: otherCode, translation))
                            .textStyle(.calloutStrong)
                            .foregroundStyle(Ink.teal)
                            .lineLimit(1)
                            .accessibilityLabel(L10n.wordsTranslationLabel(translation))
                    }
                    Spacer(minLength: 8)
                    Button(action: onLookUp) {
                        Text(L10n.wordsLookUp)
                            .textStyle(.footnoteHeavy)
                            .foregroundStyle(Ink.textSecondary)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 10)
                            .background(Ink.surfaceRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .frame(minHeight: Ink.Size.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressScale)
                    .padding(.vertical, -9) // 44 pt target without growing the card past the mockup
                }
                .padding(.top, 8)
            }
        }
        .padding(CardStyle.listItem.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground(.listItem)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var status: some View {
        switch word.status {
        case .missed:
            Text(L10n.wordsMissed)
                .textStyle(.footnoteHeavy)
                .foregroundStyle(Ink.emberSoft)
        case .found(let hints?):
            let stars = String(repeating: "★", count: RoundWord.stars(forHints: hints))
            Text(hints == 0 ? stars : "\(stars) · \(L10n.wordsHints(hints))")
                .textStyle(.footnoteHeavy)
                .foregroundStyle(hints == 0 ? Ink.success : Ink.teal)
                .accessibilityLabel(hints == 0 ? L10n.wordsStars(3)
                                    : "\(L10n.wordsStars(RoundWord.stars(forHints: hints))), \(L10n.wordsHints(hints))")
        case .found(nil):
            Text(L10n.wordsFoundLabel)
                .textStyle(.footnoteHeavy)
                .foregroundStyle(Ink.success)
        }
    }
}

/// A word to look up in the system dictionary.
private struct LookUpTerm: Identifiable {
    let term: String
    var id: String { term }
}

/// `UIReferenceLibraryViewController`: the system dictionary (it offers to download dictionaries when none
/// has the word).
private struct DictionaryView: UIViewControllerRepresentable {
    let term: String

    func makeUIViewController(context: Context) -> UIReferenceLibraryViewController {
        UIReferenceLibraryViewController(term: term)
    }

    func updateUIViewController(_ controller: UIReferenceLibraryViewController, context: Context) {}
}
