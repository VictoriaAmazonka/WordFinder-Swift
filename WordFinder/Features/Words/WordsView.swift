import SwiftUI

/// Words tab ("My words"). Learning mode ships in Phase 9; until then it explains what is coming.
struct WordsView: View {
    var body: some View {
        ComingSoonView(title: L10n.shellWordsTitle,
                       systemImage: "book.closed",
                       headline: L10n.shellWordsComingTitle,
                       message: L10n.shellWordsComingText)
    }
}
