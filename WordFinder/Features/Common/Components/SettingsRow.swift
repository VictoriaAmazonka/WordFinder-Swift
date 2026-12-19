import SwiftUI

/// Grouped settings card (Me mockup): `surface`, radius 20, rows stacked with no spacing.
/// Give every row except the first `showsSeparator: true` (the default) so a 1 pt `separator` line divides them.
struct SettingsGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(Ink.surface, in: RoundedRectangle(cornerRadius: Ink.Radius.card, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: Ink.Radius.card, style: .continuous))
    }
}

/// Row with a trailing value and chevron ("Word language   English ›"). 48 pt, padding 16, title 15/700, value muted 15/600.
struct SettingsValueRow: View {
    let title: String
    let value: String
    var showsSeparator = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .textStyle(.rowTitle)
                    .foregroundStyle(Ink.text)
                Spacer(minLength: 8)
                Text(value)
                    .textStyle(.body)
                    .foregroundStyle(Ink.textMuted)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Ink.textMuted)
                    .accessibilityHidden(true)
            }
            .settingsRowLayout(showsSeparator: showsSeparator)
        }
        .buttonStyle(SettingsRowButtonStyle())
        .accessibilityElement(children: .combine)
    }
}

/// Row with a drop-down ("Word language   English ⇅"): the trailing value opens a menu of choices beside it.
struct SettingsMenuRow<Items: View>: View {
    let title: String
    let value: String
    let accessibilityValue: String
    var showsSeparator = true
    @ViewBuilder var items: Items

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .textStyle(.rowTitle)
                .foregroundStyle(Ink.text)
                .accessibilityHidden(true) // the menu carries the title
            Spacer(minLength: 8)
            Menu {
                items
            } label: {
                HStack(spacing: 8) {
                    Text(value)
                        .textStyle(.body)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(Ink.textMuted)
                .frame(minHeight: Ink.Size.minTouch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressScale)
            .accessibilityLabel(title)
            .accessibilityValue(accessibilityValue)
        }
        .settingsRowLayout(showsSeparator: showsSeparator)
    }
}

/// Row with a switch ("Sounds", "Haptics"). 48 pt, title 15/700, `InkToggleStyle`.
struct SettingsToggleRow: View {
    let title: String
    @Binding var isOn: Bool
    var showsSeparator = true

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
                .textStyle(.rowTitle)
                .foregroundStyle(Ink.text)
        }
        .toggleStyle(.ink)
        .settingsRowLayout(showsSeparator: showsSeparator)
    }
}

/// Generic settings row with any trailing accessory.
struct SettingsRow<Accessory: View>: View {
    let title: String
    var showsSeparator = true
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .textStyle(.rowTitle)
                .foregroundStyle(Ink.text)
            Spacer(minLength: 8)
            accessory
        }
        .settingsRowLayout(showsSeparator: showsSeparator)
    }
}

/// Row that runs an action, title in `tint` (ember for "Delete my rating data"), optional spinner while busy.
struct SettingsActionRow: View {
    let title: String
    var tint: Color = Ink.ember
    var isBusy = false
    var showsSeparator = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .textStyle(.rowTitle)
                    .foregroundStyle(tint)
                Spacer(minLength: 8)
                if isBusy { ProgressView().tint(Ink.textMuted) }
            }
            .settingsRowLayout(showsSeparator: showsSeparator)
        }
        .buttonStyle(SettingsRowButtonStyle())
        .disabled(isBusy)
    }
}

private extension View {
    func settingsRowLayout(showsSeparator: Bool) -> some View {
        padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: Ink.Size.settingsRow)
            .contentShape(Rectangle())
            .overlay(alignment: .top) {
                if showsSeparator {
                    Ink.separator.frame(height: 1)
                }
            }
    }
}

private struct SettingsRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Ink.surfaceRaised : .clear)
    }
}

/// Switch from the Me mockup: 50×30, radius 15, `success` when on / `track` when off, white 22 pt knob.
struct InkToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 8)
            Button {
                configuration.isOn.toggle()
            } label: {
                Capsule()
                    .fill(configuration.isOn ? Ink.success : Ink.track)
                    .frame(width: 50, height: 30)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle()
                            .fill(.white)
                            .frame(width: 22, height: 22)
                            .padding(4)
                    }
                    .frame(minHeight: Ink.Size.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .wfAnimation(.snappy(duration: 0.2), value: configuration.isOn)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

extension ToggleStyle where Self == InkToggleStyle {
    static var ink: InkToggleStyle { InkToggleStyle() }
}
