import SwiftUI

/// Horizontal progress bar: 8 pt high, radius 4, `track` background, colored fill.
/// Game timer bar: `ProgressTrack(value:, fill: Ink.ember, track: Ink.surfaceRaised, height: 6)`.
struct ProgressTrack: View {
    /// 0…1 (clamped).
    var value: Double
    var fill: Color = Ink.ember
    var track: Color = Ink.track
    var height: CGFloat = 8
    /// Animation used when `value` changes (`Motion.timerBar` for the timer).
    var animation: Animation? = .smooth(duration: 0.3)

    var body: some View {
        let clamped = min(max(value, 0), 1)
        Capsule()
            .fill(track)
            .frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(fill)
                        .frame(width: proxy.size.width * clamped)
                }
            }
            .clipShape(Capsule())
            .wfAnimation(animation, value: clamped)
            .accessibilityElement()
            .accessibilityValue(Text(clamped, format: .percent.precision(.fractionLength(0))))
    }
}

/// Row of short dashes (Home hero "0 of 5 solved"): 28×8, radius 4, gap 6.
struct SegmentedProgress: View {
    var total: Int = 5
    var completed: Int
    var fill: Color = Ink.ember
    var track: Color = Ink.track
    var segmentWidth: CGFloat = 28
    var height: CGFloat = 8
    var spacing: CGFloat = 6

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(0..<max(total, 0), id: \.self) { index in
                Capsule()
                    .fill(index < completed ? fill : track)
                    .frame(width: segmentWidth, height: height)
            }
        }
        .wfAnimation(Motion.sheet, value: completed)
        .accessibilityElement()
    }
}
