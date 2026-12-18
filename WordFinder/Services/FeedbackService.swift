import AudioToolbox
import UIKit

/// Haptic and sound of a letter tap: the only feedback in the app (buttons and events are silent).
final class FeedbackService {
    /// The system keyboard's key click. It follows the ring/silent switch.
    private static let keyClick: SystemSoundID = 1104

    private let settings: AppSettings
    private let impact = UIImpactFeedbackGenerator(style: .light)

    init(settings: AppSettings) {
        self.settings = settings
    }

    /// A letter was added to or removed from the answer by touching the grid.
    func letterTap() {
        if settings.click { AudioServicesPlaySystemSound(Self.keyClick) }
        guard settings.vibrate else { return }
        impact.impactOccurred()
        impact.prepare()
    }
}
