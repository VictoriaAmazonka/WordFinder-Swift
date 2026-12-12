import AVFoundation
import UIKit

/// Haptics and sounds. Port of `TouchFeedbackService` and the iOS `Sound` class.
final class FeedbackService {
    private let settings: AppSettings
    private let impact = UIImpactFeedbackGenerator(style: .light)
    private let softImpact = UIImpactFeedbackGenerator(style: .soft)
    private let heavyImpact = UIImpactFeedbackGenerator(style: .heavy)
    private let rigidImpact = UIImpactFeedbackGenerator(style: .rigid)
    private let selectionFeedback = UISelectionFeedbackGenerator()
    private let notification = UINotificationFeedbackGenerator()
    private var tapPlayer: AVAudioPlayer?
    private var successPlayer: AVAudioPlayer?
    private var failPlayer: AVAudioPlayer?

    private(set) var isSoundAvailable = false

    init(settings: AppSettings) {
        self.settings = settings
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            tapPlayer = try Self.player("tap", volume: 1)
            successPlayer = try Self.player("success", volume: 0.4)
            failPlayer = try Self.player("fail", volume: 0.15)
            isSoundAvailable = true
        } catch {
            isSoundAvailable = false
        }
    }

    /// Button or letter tap: haptic + click.
    func tap() {
        haptic()
        play(tapPlayer)
    }

    func haptic() {
        guard settings.vibrate else { return }
        impact.impactOccurred()
    }

    /// Tile selected (tap or swipe onto a tile): selection haptic + tap sound.
    func select() {
        if settings.vibrate { selectionFeedback.selectionChanged() }
        play(tapPlayer)
    }

    /// Selection haptic only (e.g. a tile added while swiping, new word tick).
    func selectionTick() {
        guard settings.vibrate else { return }
        selectionFeedback.selectionChanged()
    }

    /// Hint: soft haptic.
    func soft() {
        guard settings.vibrate else { return }
        softImpact.impactOccurred()
    }

    /// Timer tick in the last seconds: short rigid haptic.
    func tick() {
        guard settings.vibrate else { return }
        rigidImpact.impactOccurred(intensity: 0.6)
    }

    /// Game over / new best: heavy haptic (+ success sound when `withSound`).
    func heavy(withSound: Bool = false) {
        if withSound { play(successPlayer) }
        guard settings.vibrate else { return }
        heavyImpact.impactOccurred()
    }

    func success() {
        play(successPlayer)
        if settings.vibrate { notification.notificationOccurred(.success) }
    }

    func fail() {
        play(failPlayer)
        if settings.vibrate { notification.notificationOccurred(.error) }
    }

    private func play(_ player: AVAudioPlayer?) {
        guard settings.click, let player else { return }
        if player.isPlaying { player.stop() }
        player.currentTime = 0
        player.play()
    }

    private static func player(_ name: String, volume: Float) throws -> AVAudioPlayer {
        guard let url = Bundle.main.url(forResource: name, withExtension: "m4a") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let player = try AVAudioPlayer(contentsOf: url)
        player.volume = volume
        player.prepareToPlay()
        return player
    }
}
