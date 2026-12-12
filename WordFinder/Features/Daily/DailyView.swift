import SwiftUI

/// Daily tab. The Daily Challenge ships in Phase 7; until then it explains what is coming.
struct DailyView: View {
    var body: some View {
        ComingSoonView(title: L10n.shellDailyScreenTitle,
                       systemImage: "calendar",
                       headline: L10n.shellDailyComingTitle,
                       message: L10n.shellDailyComingText)
    }
}
