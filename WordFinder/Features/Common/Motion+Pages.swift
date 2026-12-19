import SwiftUI

/// Tab page motion: every time a tab opens, its sections fade in and rise a little, one after another.
/// The page left behind resets at once (it is already hidden), so the entrance plays on each visit.
/// Changing the word language plays it again on the open tab, except on Me.
/// On top of that each tab has one signature move: Play's preview board finds its word, Daily's week dots fill
/// one by one, the numbers on My words and Me count up.
/// Pushed screens keep the system slide. Reduce Motion: the whole page fades in, nothing moves.
extension Motion {
    /// One section settling into place.
    static let pageEntrance = Animation.spring(duration: 0.35, bounce: 0.12)
    /// How far below its place a section starts.
    static let pageEntranceOffset: CGFloat = 16
    static let pageEntranceStagger: Double = 0.04
    /// Wait on a tab's first visit or new content, so that layout is not part of the animation.
    static let pageFirstLayout: Double = 0.03
    /// Later sections start together with this one, so the page is settled in about half a second.
    static let pageEntranceLimit = 5
    static func pageEntranceDelay(index: Int) -> Double {
        Double(min(index, pageEntranceLimit)) * pageEntranceStagger
    }

    /// Play: the preview board's word turns over letter by letter once the card has landed.
    static func previewTraceDelay(step: Int) -> Double { 0.3 + Double(step) * 0.08 }
    /// Daily: one day of the week after another.
    static func weekDotDelay(index: Int) -> Double { 0.2 + Double(index) * 0.06 }
    static let weekDot = Animation.spring(duration: 0.35, bounce: 0.4)
    /// My words and Me: numbers counting up from 0.
    static let statCountUp = Animation.timingCurve(0.2, 0.8, 0.3, 1, duration: 0.6).delay(0.1)
}

extension EnvironmentValues {
    /// False until the tab page around this view is open. True by default, for views outside the tabs.
    @Entry var isPageShown = true
}

extension View {
    /// Marks a tab's page: its `pageEntrance` sections play each time `isActive` becomes true
    /// and, on the open tab, each time `content` (what the page is about: the word language) changes.
    func tabPage(isActive: Bool, content: some Hashable & Sendable) -> some View {
        modifier(TabPageModifier(isActive: isActive, contentID: content))
    }

    /// Day `index` of Daily's week popping in. A `isFilled` day pops over an empty dashed dot.
    /// Off (`isEnabled` false) for a day that is about to play its ring burst.
    func weekDotEntrance(index: Int, isFilled: Bool, isEnabled: Bool) -> some View {
        modifier(WeekDotEntrance(index: index, isFilled: isFilled, isEnabled: isEnabled))
    }

    /// Entrance of the page's section number `index`, from the top.
    func pageEntrance(_ index: Int) -> some View {
        modifier(PageEntranceModifier(index: index))
    }
}

private struct TabPageModifier<ID: Hashable & Sendable>: ViewModifier {
    let isActive: Bool
    let contentID: ID
    /// The content the page has been laid out with. On the first visit and after a change the page is
    /// laid out and loads its data hidden, then enters.
    @State private var readyID: ID?

    func body(content: Content) -> some View {
        content
            .environment(\.isPageShown, isActive && readyID == contentID)
            .task(id: contentID) {
                try? await Task.sleep(for: .seconds(Motion.pageFirstLayout))
                guard !Task.isCancelled else { return }
                readyID = contentID
            }
    }
}

/// Vertical shift. `offset(y:)` does not animate inside a scoped `animation(_:body:)`; a geometry effect does.
private struct RiseEffect: GeometryEffect {
    var offset: CGFloat

    var animatableData: CGFloat {
        get { offset }
        set { offset = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 0, y: offset))
    }
}

private struct PageEntranceModifier: ViewModifier {
    let index: Int
    @Environment(\.isPageShown) private var isShown
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var animation: Animation? {
        guard isShown else { return nil }
        return reduceMotion ? Motion.fade : Motion.pageEntrance.delay(Motion.pageEntranceDelay(index: index))
    }

    func body(content: Content) -> some View {
        let offset = isShown || reduceMotion ? 0 : Motion.pageEntranceOffset
        // Scoped to these two effects: layout changes inside the section (fresh data) must not animate along.
        // `geometryGroup` moves the section as one piece, whatever its own parts are animating.
        content.geometryGroup().animation(animation) { section in
            section
                .opacity(isShown ? 1 : 0)
                .modifier(RiseEffect(offset: offset))
        }
    }
}

private struct WeekDotEntrance: ViewModifier {
    let index: Int
    let isFilled: Bool
    let isEnabled: Bool
    @Environment(\.isPageShown) private var isPageShown
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isShown = isPageShown || !isEnabled || reduceMotion
        let animation = isShown ? Motion.weekDot.delay(Motion.weekDotDelay(index: index)) : nil
        content
            .animation(animation) { dot in
                dot
                    .scaleEffect(isShown ? 1 : 0.4)
                    .opacity(isShown ? 1 : 0)
            }
            .background {
                if isFilled {
                    Circle()
                        .strokeBorder(Ink.borderStrong, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                        .animation(animation) { $0.opacity(isShown ? 0 : 1) }
                }
            }
    }
}

/// A whole number that counts up from 0 each time its page opens, and rolls on when it changes.
/// Reduce Motion: the final number at once.
struct PageCountText: View {
    let count: Int
    @Environment(\.isPageShown) private var isPageShown
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = isPageShown || reduceMotion ? count : 0
        CountingNumberText(value: Double(shown))
            .animation(isPageShown && !reduceMotion ? Motion.statCountUp : nil, value: shown)
            .accessibilityLabel(Text(verbatim: "\(count)"))
    }
}
