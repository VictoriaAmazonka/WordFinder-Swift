import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @State private var proWords = 0

    var body: some View {
        @Bindable var settings = app.settings
        let isPro = app.store.isPro
        ZStack {
            ScreenBackground()
            VStack(spacing: 0) {
                Spacer()
                VStack(spacing: 36) {
                    Text(L10n.settings)
                        .headline()
                        .tracking(1)
                        .accessibilityAddTraits(.isHeader)

                    VStack(spacing: 14) {
                        toggleRow(L10n.vibrate, isOn: $settings.vibrate)
                        if app.feedback.isSoundAvailable {
                            toggleRow(L10n.sound, isOn: $settings.click)
                        }
                        cycleRow(L10n.dictionary, value: L10n.language(settings.language)) {
                            settings.language = settings.language == .english ? .ukrainian : .english
                        }
                        cycleRow(L10n.theme, value: L10n.theme(settings.theme)) {
                            settings.theme = settings.theme.next
                        }
                    }
                    .frame(maxWidth: 320)

                    Button(L10n.mainMenu) {
                        app.feedback.tap()
                        router.popToRoot()
                    }
                    .buttonStyle(.menu)
                }
                .padding(.horizontal, 40)
                Spacer()
                if isPro {
                    Label(L10n.premiumActive, systemImage: "checkmark.seal.fill")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.wfPrimary)
                        .padding(.bottom, 30)
                } else {
                    PremiumCard(message: L10n.premiumUpgrade(proWords: proWords), source: .settings)
                        .padding([.horizontal, .bottom], 20)
                }
            }
        }
        .overlay(alignment: .topLeading) {
            BackButton {
                app.feedback.tap()
                router.popToRoot()
            }
            .padding(.leading, 6)
            .padding(.top, 4)
        }
        .onSwipeBack { router.popToRoot() }
        .onAppear { proWords = app.repository?.countProWords() ?? 0 }
        .onChange(of: settings.language) { proWords = app.repository?.countProWords() ?? 0 }
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title).normalLabel()
        }
        .tint(Color.wfPrimary)
        .onChange(of: isOn.wrappedValue) { app.feedback.tap() }
    }

    private func cycleRow(_ title: String, value: String, action: @escaping () -> Void) -> some View {
        HStack {
            Text(title).normalLabel()
            Spacer()
            Button {
                app.feedback.tap()
                action()
            } label: {
                Text(value)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(minWidth: 120)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 12)
                    .background(Color.wfPrimary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .accessibilityLabel("\(title): \(value)")
        }
    }
}
