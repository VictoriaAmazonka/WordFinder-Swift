import Foundation
import Observation

/// Countdown with a hint penalty, plus a count of seconds played (pauses excluded) in every mode.
/// Pausing is reason-based, so a dialog and the app going to the background don't resume each other.
@Observable
final class GameTimer {
    enum PauseReason: Hashable {
        case background
        case dialog
    }

    private(set) var secondsLeft = 0
    private(set) var isFreeplay = true
    /// Seconds played since `start` (pauses excluded). Runs in freeplay too; observed by the Daily clock.
    private(set) var elapsedSeconds = 0

    @ObservationIgnored var onTimeOver: (() -> Void)?
    @ObservationIgnored private var pendingPenalty = 0
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var pauseReasons: Set<PauseReason> = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let tickInterval: Duration

    init(tickInterval: Duration = .seconds(1)) {
        self.tickInterval = tickInterval
    }

    /// `seconds == nil` means freeplay: the timer never runs out.
    func start(seconds: Int?) {
        isFreeplay = seconds == nil
        secondsLeft = seconds ?? 0
        pendingPenalty = 0
        elapsedSeconds = 0
        isStarted = true
        reconcile()
    }

    func stop() {
        isStarted = false
        reconcile()
    }

    func pause(_ reason: PauseReason) {
        pauseReasons.insert(reason)
        reconcile()
    }

    func resume(_ reason: PauseReason) {
        pauseReasons.remove(reason)
        reconcile()
    }

    /// "+30 s" after the clock ran out (Phase 8): adds time and runs again (pauses still apply).
    func extend(by seconds: Int) {
        guard !isFreeplay, seconds > 0 else { return }
        secondsLeft += seconds
        pendingPenalty = 0
        isStarted = true
        reconcile()
    }

    /// Applied on the next tick, like the MAUI app.
    func addPenalty(seconds: Int) {
        pendingPenalty += seconds
    }

    /// One second passes. Public for tests.
    func tick() {
        guard isStarted else { return }
        elapsedSeconds += 1
        guard !isFreeplay else { return }
        secondsLeft = max(0, secondsLeft - 1 - pendingPenalty)
        pendingPenalty = 0
        if secondsLeft == 0 {
            stop()
            onTimeOver?()
        }
    }

    private func reconcile() {
        let shouldRun = isStarted && pauseReasons.isEmpty
        if shouldRun, task == nil {
            let interval = tickInterval
            task = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: interval)
                    guard !Task.isCancelled else { return }
                    self?.tick()
                }
            }
        } else if !shouldRun {
            task?.cancel()
            task = nil
        }
    }
}
