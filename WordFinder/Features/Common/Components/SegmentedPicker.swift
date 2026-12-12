import SwiftUI

/// Segmented control from the Categories / My words mockups.
/// Selected segment: `text` fill with dark 800 label; others: `textSecondary` 700 (locked: gold with a lock).
struct SegmentedPicker<Value: Hashable>: View {
    enum Size: Sendable {
        /// Full width, equal segments: track padding 4, radius 16; segment 44 pt, radius 12, 15 pt (Categories).
        case regular
        /// Intrinsic width: track padding 3, radius 14; segment 38 pt, min width 50, radius 11, 14 pt (EN/UA).
        case compact
    }

    let options: [Value]
    @Binding var selection: Value
    var size: Size = .regular
    /// Label for each option (already localized).
    let title: (Value) -> String
    /// Premium-locked options draw in gold with a lock.
    var isLocked: (Value) -> Bool = { _ in false }
    /// Called instead of selecting when a locked option is tapped (e.g. open the paywall).
    var onLockedTap: ((Value) -> Void)? = nil

    @Namespace private var namespace

    var body: some View {
        HStack(spacing: size == .regular ? 4 : 0) {
            ForEach(options, id: \.self) { option in
                segment(option)
            }
        }
        .padding(size == .regular ? 4 : 3)
        .background(Ink.surface, in: RoundedRectangle(cornerRadius: size == .regular ? Ink.Radius.row : 14, style: .continuous))
        .wfAnimation(.snappy(duration: 0.25), value: selection)
    }

    private func segment(_ option: Value) -> some View {
        let isSelected = option == selection
        let locked = isLocked(option)
        let radius: CGFloat = size == .regular ? Ink.Radius.segment : 11
        return Button {
            if locked, let onLockedTap {
                onLockedTap(option)
            } else {
                selection = option
            }
        } label: {
            HStack(spacing: 6) {
                Text(title(option))
                    .textStyle(TypeStyle(family: .manrope, size: size == .regular ? 15 : 14,
                                         weight: isSelected ? .heavy : .bold, relativeTo: .subheadline))
                if locked && !isSelected {
                    Image(systemName: "lock")
                        .font(.system(size: 12, weight: .bold))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(isSelected ? Ink.textOnLight : (locked ? Ink.gold : Ink.textSecondary))
            .padding(.horizontal, 10)
            .frame(maxWidth: size == .regular ? .infinity : nil)
            .frame(minWidth: size == .compact ? 50 : nil)
            .frame(height: size == .regular ? 44 : 38)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Ink.text)
                        .matchedGeometryEffect(id: "selection", in: namespace)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension SegmentedPicker where Value: CustomStringConvertible {
    init(options: [Value], selection: Binding<Value>, size: Size = .regular) {
        self.init(options: options, selection: selection, size: size, title: { $0.description })
    }
}
