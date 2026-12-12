import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @State private var isChoosingMode = false

    var body: some View {
        ZStack {
            ScreenBackground()
            VStack(spacing: 20) {
                Text(verbatim: "Word Finder")
                    .headline()
                    .tracking(1)
                    .accessibilityAddTraits(.isHeader)

                Button(L10n.playGame) {
                    app.feedback.tap()
                    isChoosingMode = true
                }
                .buttonStyle(.menuAccent)

                Button(L10n.bestScore) {
                    app.feedback.tap()
                    router.push(.bestScore)
                }
                .buttonStyle(.menu)

                Button(L10n.settings) {
                    app.feedback.tap()
                    router.push(.settings)
                }
                .buttonStyle(.menu)
            }
        }
        .popup(isPresented: isChoosingMode, onDismiss: { isChoosingMode = false }) {
            VStack(spacing: 16) {
                Text(L10n.gameDuration)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color.wfText)
                ForEach(GameMode.all, id: \.self) { mode in
                    Button(L10n.mode(mode)) {
                        app.feedback.tap()
                        isChoosingMode = false
                        router.startGame(mode)
                    }
                    .buttonStyle(.menu)
                }
            }
        }
    }
}
