import SwiftUI

/// Tab placeholder for a feature from a later phase: screen title as in the mockup header and a card
/// that explains what is coming. No sample data.
struct ComingSoonView: View {
    let title: String
    let systemImage: String
    let headline: String
    let message: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .textStyle(.screenTitle)
                    .foregroundStyle(Ink.text)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)

                Card(style: .section) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top) {
                            Image(systemName: systemImage)
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundStyle(Ink.ember)
                                .frame(width: 52, height: 52)
                                .background(Ink.emberBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .accessibilityHidden(true)
                            Spacer(minLength: 8)
                            SoonChip()
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(headline)
                                .textStyle(.cardTitle)
                                .foregroundStyle(Ink.text)
                            Text(message)
                                .textStyle(.callout)
                                .foregroundStyle(Ink.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.top, 14)
            }
            .padding(.horizontal, Ink.Space.screen)
            .padding(.bottom, 24)
            .pageWidth()
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Ink.background)
    }
}
