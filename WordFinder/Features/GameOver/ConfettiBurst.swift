import SwiftUI

/// Game over confetti (GameOver.dc.html). Nine pieces come to rest where the mockup draws them;
/// a ring of extra pieces bursts past them and fades. Coordinates are mockup points on a 390 pt wide
/// artboard, measured from the top of the safe area (mockup y − 58). Hidden until `isBursting`;
/// renders nothing with Reduce Motion (confetti off). Never takes touches.
struct ConfettiBurst: View {
    let isBursting: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false
    @State private var burst = false
    @State private var faded = false

    /// Where the pieces come from: the centre of the big score.
    static let origin = CGPoint(x: 195, y: 132)
    static let artboardWidth: CGFloat = 390

    struct Piece: Identifiable {
        let id: Int
        let position: CGPoint
        let size: CGSize
        let radius: CGFloat
        let rotation: Double
        let color: Color
    }

    /// Resting pieces, straight from the mockup (left/top + half the size = centre).
    static let restingPieces: [Piece] = [
        piece(0, x: 34, y: 92, w: 10, h: 16, r: 3, rot: 24, Ink.ember),
        piece(1, x: 80, y: 150, w: 8, h: 8, r: 4, rot: 0, Ink.teal),
        piece(2, x: 62, y: 228, w: 12, h: 6, r: 2, rot: -30, Ink.gold),
        piece(3, x: 300, y: 84, w: 10, h: 16, r: 3, rot: -18, Ink.success),
        piece(4, x: 340, y: 170, w: 9, h: 9, r: 5, rot: 0, Ink.ember),
        piece(5, x: 318, y: 246, w: 12, h: 6, r: 2, rot: 40, Ink.teal),
        piece(6, x: 196, y: 70, w: 8, h: 14, r: 3, rot: 60, Ink.gold),
        piece(7, x: 120, y: 60, w: 7, h: 7, r: 4, rot: 0, Ink.text),
        piece(8, x: 262, y: 126, w: 7, h: 7, r: 4, rot: 0, Ink.text),
    ]

    /// Burst pieces: an even ring around the score, deterministic so every celebration looks the same.
    static let burstPieces: [Piece] = (0..<14).map { index in
        let angle = (Double(index) / 14 + 0.03 * Double(index % 3)) * 2 * .pi
        let distance = 150 + Double((index * 37) % 60)
        let color = Ink.confetti[index % Ink.confetti.count]
        let isStrip = index.isMultiple(of: 2)
        return Piece(id: 100 + index,
                     position: CGPoint(x: origin.x + cos(angle) * distance, y: origin.y + sin(angle) * distance * 0.8),
                     size: isStrip ? CGSize(width: 6, height: 12) : CGSize(width: 7, height: 7),
                     radius: isStrip ? 2 : 3.5,
                     rotation: Double((index * 53) % 180) + 180,
                     color: color)
    }

    private static func piece(_ id: Int, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, r: CGFloat,
                              rot: Double, _ color: Color) -> Piece {
        Piece(id: id, position: CGPoint(x: x + w / 2, y: y - 58 + h / 2),
              size: CGSize(width: w, height: h), radius: r, rotation: rot, color: color)
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / Self.artboardWidth
            let originX = Self.origin.x * scale
            if !reduceMotion {
                ZStack(alignment: .topLeading) {
                    ForEach(Self.burstPieces) { piece in
                        shape(piece)
                            .rotationEffect(.degrees(burst ? piece.rotation : 0))
                            .scaleEffect(burst ? 1 : 0.2)
                            .position(x: burst ? piece.position.x * scale : originX,
                                      y: burst ? piece.position.y + (faded ? 40 : 0) : Self.origin.y)
                            .opacity(burst && !faded ? 1 : 0)
                    }
                    ForEach(Self.restingPieces) { piece in
                        shape(piece)
                            .rotationEffect(.degrees(settled ? piece.rotation : piece.rotation - 180))
                            .scaleEffect(settled ? 1 : 0.2)
                            .position(x: settled ? piece.position.x * scale : originX,
                                      y: settled ? piece.position.y : Self.origin.y)
                            .opacity(settled ? 1 : 0)
                            .animation(Motion.confettiSettle.delay(Double(piece.id) * Motion.confettiStagger), value: settled)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: isBursting, initial: true) { _, isBursting in
            guard isBursting, !reduceMotion, !settled else { return }
            settled = true
            withAnimation(Motion.confettiBurst) { burst = true }
            withAnimation(Motion.confettiFade) { faded = true }
        }
    }

    private func shape(_ piece: Piece) -> some View {
        RoundedRectangle(cornerRadius: piece.radius, style: .continuous)
            .fill(piece.color)
            .frame(width: piece.size.width, height: piece.size.height)
    }
}
