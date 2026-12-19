import SwiftUI

/// One finished screenshot: headline, subtitle and the app screen in a device frame, in real pixels.
struct Poster: View {
    let shot: Shot
    let locale: StoreLocale
    let device: Device
    let screen: NSImage

    private var copy: Copy { shot.copy[locale]! }
    private var size: CGSize { device.size }
    private var isPad: Bool { device == .iPad }
    private var crop: CGRect? { isPad ? shot.iPadCrop : nil }

    var body: some View {
        ZStack {
            background
            tiles
            VStack(spacing: 0) {
                caption
                    .padding(.top, isPad ? 130 : 120)
                Spacer(minLength: 0)
                if let crop { panel(crop) } else { framedScreen }
                Spacer(minLength: 0)
                if shot.showsPremium {
                    Text(premiumNote(locale))
                        .font(.custom("Manrope", size: isPad ? 34 : 27).weight(.medium))
                        .foregroundStyle(Palette.muted)
                }
            }
            .padding(.bottom, isPad ? 60 : 50)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private var caption: some View {
        VStack(spacing: isPad ? 28 : 26) {
            VStack(spacing: isPad ? 4 : 2) {
                ForEach(Array(copy.headline.enumerated()), id: \.offset) { index, line in
                    Text(line)
                        .foregroundStyle(index == copy.accentLine ? shot.accent : Palette.text)
                }
            }
            .font(.custom("Unbounded", size: headlineSize).weight(.bold))
            .lineLimit(1)
            Text(copy.subtitle)
                .font(.custom("Manrope", size: isPad ? 54 : 43).weight(.semibold))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, isPad ? 120 : 60)
    }

    /// Both lines share one size: the longest one decides.
    private var headlineSize: CGFloat {
        let maximum: CGFloat = isPad ? 146 : 112
        let font = NSFont(name: "Unbounded", size: 100)!
        let bold = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        let widest = copy.headline.map { ($0 as NSString).size(withAttributes: [.font: bold]).width }.max() ?? 1
        return min(maximum, (size.width - (isPad ? 280 : 130)) / (widest * 1.06) * 100)
    }

    // MARK: - App screen

    private var framedScreen: some View {
        let height: CGFloat = (isPad ? 1960 : 1930) - (shot.showsPremium ? 50 : 0)
        let width = height * size.width / size.height
        let radius: CGFloat = isPad ? 46 : 124
        let bezel: CGFloat = isPad ? 36 : 20
        return Image(nsImage: screen)
            .resizable()
            .interpolation(.high)
            .frame(width: width, height: height)
            .overlay {
                if isPad { // Hides the iPadOS window resize handle: the bottom right corner mirrors the empty left one
                    Image(nsImage: screen).resizable().interpolation(.high).scaleEffect(x: -1)
                        .mask(alignment: .bottomTrailing) { Rectangle().frame(width: width * 0.05, height: width * 0.05) }
                }
            }
            .overlay(alignment: .top) {
                if !isPad { // Dynamic Island: not part of simulator screenshots
                    Capsule().fill(.black).frame(width: width * 0.31, height: width * 0.092).padding(.top, width * 0.035)
                }
            }
            .clipShape(.rect(cornerRadius: radius, style: .continuous))
            .padding(bezel)
            .background(Color(hex: 0x05080C), in: .rect(cornerRadius: radius + bezel, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius + bezel, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color(hex: 0x8A9AAF), Color(hex: 0x3A4B62), Color(hex: 0x6B7C92)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 5)
            }
            .shadow(color: .black.opacity(0.55), radius: 70, y: 40)
    }

    /// An enlarged part of the real screen.
    private func panel(_ crop: CGRect) -> some View {
        let scale = min(1700 / (size.width * crop.width), 1900 / (size.height * crop.height))
        let width = size.width * crop.width * scale
        let height = size.height * crop.height * scale
        return Image(nsImage: screen)
            .resizable()
            .interpolation(.high)
            .frame(width: size.width * scale, height: size.height * scale)
            .offset(x: -size.width * crop.minX * scale, y: -size.height * crop.minY * scale)
            .frame(width: width, height: height, alignment: .topLeading)
            .clipped()
            .padding(.vertical, 36)
            .background(Palette.background)
            .clipShape(.rect(cornerRadius: 90, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 90, style: .continuous).strokeBorder(Color(hex: 0x3A4B62), lineWidth: 5)
            }
            .shadow(color: .black.opacity(0.55), radius: 70, y: 40)
    }

    // MARK: - Background

    private var background: some View {
        ZStack {
            Palette.background
            RadialGradient(colors: [shot.accent.opacity(0.42), .clear], center: UnitPoint(x: 0.5, y: 0.45),
                           startRadius: 0, endRadius: size.width * 0.95)
            RadialGradient(colors: [shot.accent.opacity(0.20), .clear], center: UnitPoint(x: 1, y: 0),
                           startRadius: 0, endRadius: size.width * 0.8)
        }
    }

    /// Letter tiles peeking out from behind the device.
    private var tiles: some View {
        let side: CGFloat = isPad ? 210 : 150
        let spots: [(x: CGFloat, y: CGFloat, angle: Double, isAccent: Bool)] = isPad
            ? [(0.07, 0.31, -12, true), (0.93, 0.44, 10, false), (0.07, 0.72, 10, false), (0.93, 0.86, -10, true)]
            : [(0.075, 0.30, -12, true), (0.925, 0.43, 10, false), (0.075, 0.70, 10, false), (0.925, 0.86, -10, true)]
        return ForEach(Array(zip(copy.tiles, spots).enumerated()), id: \.offset) { _, item in
            let (letter, spot) = item
            Text(letter)
                .font(.custom("Unbounded", size: side * 0.48).weight(.bold))
                .foregroundStyle(spot.isAccent ? Palette.background : Palette.text)
                .frame(width: side, height: side)
                .background(spot.isAccent ? shot.accent : Palette.tile, in: .rect(cornerRadius: side * 0.27, style: .continuous))
                .shadow(color: .black.opacity(0.4), radius: 30, y: 16)
                .rotationEffect(.degrees(spot.angle))
                .position(x: size.width * spot.x, y: size.height * spot.y)
        }
    }
}
