// WordFinder app icon generator ("Ink & Ember").
//
// Usage (from the repo root):
//   swift Design/AppIcon/make_icon.swift [outputDir]
// Default outputDir: Design/AppIcon/candidates
//
// Writes, for each candidate D, E, F (and A, B, C when the second argument is "all"):
//   <X>-light.png, <X>-dark.png, <X>-tinted.png  (1024x1024)
//   <X>-light.svg, <X>-dark.svg, <X>-tinted.svg  (glyphs converted to outlines, no font needed)
// plus comparison.png (the previous icon, B, next to D, E, F) and, with "all", preview.png (squircle-masked, at 1024 / 180 / 60 px, with dark and tinted variants).
//
// Only CoreGraphics / CoreText / ImageIO; the Unbounded and Manrope variable fonts are
// loaded from WordFinder/Resources/Fonts.

import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Paths and fonts

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let repoRoot: URL = {
    // Script lives in <repo>/Design/AppIcon/; fall back to the current directory.
    let guess = scriptURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    if FileManager.default.fileExists(atPath: guess.appendingPathComponent("WordFinder/Resources/Fonts").path) { return guess }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
}()
let outDir = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1])
    : repoRoot.appendingPathComponent("Design/AppIcon/candidates")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func loadFont(_ file: String, weight: CGFloat, size: CGFloat) -> CTFont {
    let url = repoRoot.appendingPathComponent("WordFinder/Resources/Fonts/\(file)") as CFURL
    CTFontManagerRegisterFontsForURL(url, .process, nil)
    guard let descs = CTFontManagerCreateFontDescriptorsFromURL(url) as? [CTFontDescriptor], let base = descs.first else {
        fatalError("Cannot load font \(file)")
    }
    let wght = 0x77676874 // 'wght'
    let desc = CTFontDescriptorCreateCopyWithAttributes(base, [kCTFontVariationAttribute: [wght: weight]] as CFDictionary)
    return CTFontCreateWithFontDescriptor(desc, size, nil)
}

/// Outline of `text` in `font`, y-down, origin at the baseline start.
func textPath(_ text: String, font: CTFont) -> CGPath {
    let attr = NSAttributedString(string: text, attributes: [kCTFontAttributeName as NSAttributedString.Key: font])
    let line = CTLineCreateWithAttributedString(attr)
    let out = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let n = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: n)
        var pos = [CGPoint](repeating: .zero, count: n)
        CTRunGetGlyphs(run, CFRange(location: 0, length: n), &glyphs)
        CTRunGetPositions(run, CFRange(location: 0, length: n), &pos)
        for i in 0..<n {
            guard let g = CTFontCreatePathForGlyph(font, glyphs[i], nil) else { continue }
            var t = CGAffineTransform(translationX: pos[i].x, y: 0).scaledBy(x: 1, y: -1)
            if let p = g.copy(using: &t) { out.addPath(p) }
        }
    }
    return out
}

/// Glyph outline centered (by its ink bounds) on `center`, with an optional optical nudge.
func centeredText(_ text: String, font: CTFont, center: CGPoint, nudge: CGPoint = .zero) -> CGPath {
    let p = textPath(text, font: font)
    let b = p.boundingBoxOfPath
    var t = CGAffineTransform(translationX: center.x - b.midX + nudge.x, y: center.y - b.midY + nudge.y)
    return p.copy(using: &t)!
}

// MARK: - Scene model (y-down, 1024 canvas)

struct RGBA { var r, g, b, a: CGFloat
    init(_ hex: UInt32, _ a: CGFloat = 1) {
        r = CGFloat((hex >> 16) & 0xFF) / 255; g = CGFloat((hex >> 8) & 0xFF) / 255; b = CGFloat(hex & 0xFF) / 255; self.a = a
    }
    init(gray: CGFloat, _ a: CGFloat = 1) { r = gray; g = gray; b = gray; self.a = a }
    var cg: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    var svg: String { String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255))) }
}

enum Variant: String, CaseIterable { case light, dark, tinted }

/// Semantic roles -> colors, per appearance.
enum Role { case ground, tile, tileLip, tileText, ember, emberHot, emberLip, emberText, teal, tealBg, grid, field, fieldText }

func color(_ role: Role, _ v: Variant) -> RGBA? {
    switch v {
    case .light, .dark:
        switch role {
        case .ground: return v == .light ? RGBA(0x0E1621) : nil // dark: transparent, system supplies the backdrop
        case .tile: return RGBA(0x1F2D3F)
        case .tileLip: return RGBA(0x16212F)
        case .tileText: return RGBA(0xF2F5F8)
        case .ember: return RGBA(0xFF8F5E)
        case .emberHot: return RGBA(0xFFB18E)
        case .emberLip: return RGBA(0xD9683A)
        case .emberText: return RGBA(0x1A0E08)
        case .teal: return RGBA(0x5CC6D6)
        case .tealBg: return RGBA(0x14303A)
        case .grid: return RGBA(0x172231)
        // Full-bleed ember icon (D): in dark mode the ground goes away and the letter turns ember.
        case .field: return v == .light ? RGBA(0xFF8F5E) : nil
        case .fieldText: return v == .light ? RGBA(0x0E1621) : RGBA(0xFF8F5E)
        }
    case .tinted: // luminance only; the system multiplies in the user's tint
        switch role {
        case .ground: return RGBA(gray: 0)
        case .tile: return RGBA(gray: 0.20)
        case .tileLip: return RGBA(gray: 0.12)
        case .tileText: return RGBA(gray: 0.78)
        case .ember: return RGBA(gray: 1.0)
        case .emberHot: return RGBA(gray: 1.0)
        case .emberLip: return RGBA(gray: 0.72)
        case .emberText: return RGBA(gray: 0.0)
        case .teal: return RGBA(gray: 0.62)
        case .tealBg: return RGBA(gray: 0.16)
        case .grid: return RGBA(gray: 0.10)
        case .field: return RGBA(gray: 0)
        case .fieldText: return RGBA(gray: 1.0)
        }
    }
}

struct Item {
    var path: CGPath
    var fill: Role? = nil
    var stroke: Role? = nil
    var lineWidth: CGFloat = 0
    var dash: [CGFloat] = []
    var alpha: CGFloat = 1
}

struct Candidate { let id: String; let note: String; let items: [Item] }

let S: CGFloat = 1024

func rrect(_ r: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil) }

/// A game tile: lip (bottom shade, like the mockup's inset shadow) + face.
func tile(_ r: CGRect, face: Role, lip: Role?, radius: CGFloat) -> [Item] {
    var out: [Item] = []
    if let lip { out.append(Item(path: rrect(r, radius), fill: lip)) }
    let lipH = lip == nil ? 0 : r.height * 0.05
    let faceRect = CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height - lipH)
    out.append(Item(path: rrect(faceRect, radius), fill: face))
    return out
}

/// Thick connector (ember "bridge") between two tile rects sharing an edge.
func bridge(_ a: CGRect, _ b: CGRect, thickness: CGFloat) -> CGPath {
    let ca = CGPoint(x: a.midX, y: a.midY), cb = CGPoint(x: b.midX, y: b.midY)
    if abs(ca.y - cb.y) < 1 { // horizontal
        let x0 = min(a.maxX, b.maxX) - 2, x1 = max(a.minX, b.minX) + 2
        return CGPath(rect: CGRect(x: x0, y: ca.y - thickness / 2, width: x1 - x0, height: thickness), transform: nil)
    } else {
        let y0 = min(a.maxY, b.maxY) - 2, y1 = max(a.minY, b.minY) + 2
        return CGPath(rect: CGRect(x: ca.x - thickness / 2, y: y0, width: thickness, height: y1 - y0), transform: nil)
    }
}

func polyline(_ pts: [CGPoint]) -> CGPath {
    let p = CGMutablePath(); p.addLines(between: pts); return p
}

// MARK: - Candidates

func unbounded(_ size: CGFloat, _ weight: CGFloat = 800) -> CTFont { loadFont("Unbounded-Variable.ttf", weight: weight, size: size) }

/// A: 3x3 crop of the grid. Ember path A -> M -> O (O is the current, lighter tile),
/// teal dashed hint on the next tile. Letters exist in both Latin and Cyrillic.
func candidateA() -> Candidate {
    let n = 3, t: CGFloat = 268, gap: CGFloat = 30
    let total = CGFloat(n) * t + CGFloat(n - 1) * gap
    let origin = (S - total) / 2
    let radius = t * 16 / 60
    func rect(_ r: Int, _ c: Int) -> CGRect { CGRect(x: origin + CGFloat(c) * (t + gap), y: origin + CGFloat(r) * (t + gap), width: t, height: t) }
    let letters = [["K", "A", "T"], ["O", "M", "E"], ["X", "P", "H"]]
    let path = [(0, 1), (1, 1), (1, 0)]     // A, M, O
    let hint = (2, 0)                        // X: next tile
    let font = unbounded(150, 800)
    var items: [Item] = [Item(path: CGPath(rect: CGRect(x: 0, y: 0, width: S, height: S), transform: nil), fill: .ground)]
    // Ember bridges behind the tiles so the path reads as one continuous stroke.
    for i in 0..<(path.count - 1) {
        items.append(Item(path: bridge(rect(path[i].0, path[i].1), rect(path[i + 1].0, path[i + 1].1), thickness: t * 0.34), fill: .ember))
    }
    for r in 0..<n { for c in 0..<n {
        let rr = rect(r, c)
        let idx = path.firstIndex { $0 == (r, c) }
        let isHint = hint == (r, c)
        var textRole: Role = .tileText
        if let idx {
            items += tile(rr, face: idx == path.count - 1 ? .emberHot : .ember, lip: .emberLip, radius: radius)
            textRole = .emberText
        } else if isHint {
            items.append(Item(path: rrect(rr, radius), fill: .tealBg))
            let inset = rr.insetBy(dx: 7, dy: 7)
            items.append(Item(path: rrect(inset, radius - 7), stroke: .teal, lineWidth: 14, dash: [34, 22]))
            textRole = .teal
        } else {
            items += tile(rr, face: .tile, lip: .tileLip, radius: radius)
        }
        let lipH = idx != nil || !isHint ? t * 0.05 : 0
        let center = CGPoint(x: rr.midX, y: rr.midY - lipH / 2)
        items.append(Item(path: centeredText(letters[r][c], font: font, center: center), fill: textRole))
    }}
    return Candidate(id: "A", note: "3x3 grid crop, ember path A-M-O with teal dashed hint tile", items: items)
}

/// B: 2x2 big tiles. "W" and "F" selected (ember, joined), bottom row: one plain tile and the
/// teal dashed hint tile.
func candidateB() -> Candidate {
    let t: CGFloat = 392, gap: CGFloat = 44
    let total = 2 * t + gap
    let origin = (S - total) / 2
    let radius = t * 16 / 60
    func rect(_ r: Int, _ c: Int) -> CGRect { CGRect(x: origin + CGFloat(c) * (t + gap), y: origin + CGFloat(r) * (t + gap), width: t, height: t) }
    let font = unbounded(230, 800)
    var items: [Item] = [Item(path: CGPath(rect: CGRect(x: 0, y: 0, width: S, height: S), transform: nil), fill: .ground)]
    items.append(Item(path: bridge(rect(0, 0), rect(0, 1), thickness: t * 0.30), fill: .ember))
    items.append(Item(path: bridge(rect(0, 1), rect(1, 1), thickness: t * 0.30), fill: .ember))
    items += tile(rect(0, 0), face: .ember, lip: .emberLip, radius: radius)
    items += tile(rect(0, 1), face: .ember, lip: .emberLip, radius: radius)
    items += tile(rect(1, 1), face: .emberHot, lip: .emberLip, radius: radius)
    let lip = t * 0.05
    func c(_ r: Int, _ col: Int) -> CGPoint { let rr = rect(r, col); return CGPoint(x: rr.midX, y: rr.midY - lip / 2) }
    items.append(Item(path: centeredText("W", font: font, center: c(0, 0)), fill: .emberText))
    items.append(Item(path: centeredText("F", font: font, center: c(0, 1), nudge: CGPoint(x: 6, y: 0)), fill: .emberText))
    items.append(Item(path: centeredText("O", font: font, center: c(1, 1)), fill: .emberText))
    // Hint tile: teal dashed outline, teal glow dot (the "next tile" cue).
    let h = rect(1, 0)
    items.append(Item(path: rrect(h, radius), fill: .tealBg))
    items.append(Item(path: rrect(h.insetBy(dx: 9, dy: 9), radius - 9), stroke: .teal, lineWidth: 18, dash: [46, 30]))
    items.append(Item(path: centeredText("?", font: font, center: CGPoint(x: h.midX, y: h.midY)), fill: .teal))
    return Candidate(id: "B", note: "2x2 big tiles: ember W-F-O path, teal dashed hint tile", items: items)
}

/// C: one bold ember "W" tile, with the path line arriving from neighbouring grid points
/// (faint tiles bleed off the edges) and a teal next-step dot.
func candidateC() -> Candidate {
    var items: [Item] = [Item(path: CGPath(rect: CGRect(x: 0, y: 0, width: S, height: S), transform: nil), fill: .ground)]
    // Faint background grid (3x3, bleeding off the canvas), center cell is the hero tile.
    let t: CGFloat = 300, gap: CGFloat = 36
    let step = t + gap
    let c0 = S / 2 - t / 2
    for r in -1...1 { for c in -1...1 where !(r == 0 && c == 0) {
        let rr = CGRect(x: c0 + CGFloat(c) * step, y: c0 + CGFloat(r) * step, width: t, height: t)
        items.append(Item(path: rrect(rr, t * 16 / 60), fill: .grid))
    }}
    // Path line from the bottom-left cell, up, then right into the hero tile.
    let center = CGPoint(x: S / 2, y: S / 2)
    let p0 = CGPoint(x: center.x - step, y: center.y + step)
    let p1 = CGPoint(x: center.x - step, y: center.y)
    let lineW: CGFloat = 64
    items.append(Item(path: polyline([p0, p1, center]), stroke: .ember, lineWidth: lineW))
    items.append(Item(path: CGPath(ellipseIn: CGRect(x: p0.x - 62, y: p0.y - 62, width: 124, height: 124), transform: nil), fill: .ember))
    items.append(Item(path: CGPath(ellipseIn: CGRect(x: p1.x - 50, y: p1.y - 50, width: 100, height: 100), transform: nil), fill: .ember))
    // Teal hint: dashed ring on the next cell (right).
    let hc = CGPoint(x: center.x + step, y: center.y)
    items.append(Item(path: CGPath(ellipseIn: CGRect(x: hc.x - 64, y: hc.y - 64, width: 128, height: 128), transform: nil), stroke: .teal, lineWidth: 18, dash: [30, 20.2]))
    // Hero tile.
    let hero = CGRect(x: c0 - 40, y: c0 - 40, width: t + 80, height: t + 80)
    items += tile(hero, face: .ember, lip: .emberLip, radius: hero.width * 16 / 60)
    items.append(Item(path: centeredText("W", font: unbounded(250, 800), center: CGPoint(x: hero.midX, y: hero.midY - hero.height * 0.025)), fill: .emberText))
    return Candidate(id: "C", note: "single hero ember W tile, path line with nodes arriving from the grid, teal dashed hint ring", items: items)
}

// MARK: - Plain set (D, E, F): flat, one idea each, readable at 29 pt

func fullBleed(_ role: Role) -> Item { Item(path: CGPath(rect: CGRect(x: 0, y: 0, width: S, height: S), transform: nil), fill: role) }

/// D: one big "W" on full-bleed ember. Nothing else.
func candidateD() -> Candidate {
    let w = centeredText("W", font: unbounded(560, 800), center: CGPoint(x: S / 2, y: S / 2))
    return Candidate(id: "D", note: "Big letter", items: [fullBleed(.field), Item(path: w, fill: .fieldText)])
}

/// E: "W" drawn as one connected path, like a swipe across the grid; the light dot is the current letter.
func candidateE() -> Candidate {
    let top: CGFloat = 310, bottom: CGFloat = 714, mid: CGFloat = 430
    let pts = [CGPoint(x: 200, y: top), CGPoint(x: 352, y: bottom), CGPoint(x: 512, y: mid), CGPoint(x: 672, y: bottom), CGPoint(x: 824, y: top)]
    let end = pts[4], d: CGFloat = 212
    return Candidate(id: "E", note: "One path", items: [
        fullBleed(.ground),
        Item(path: polyline(pts), stroke: .ember, lineWidth: 146),
        Item(path: CGPath(ellipseIn: CGRect(x: end.x - d / 2, y: end.y - d / 2, width: d, height: d), transform: nil), fill: .tileText),
    ])
}

/// F: letterless 3x3 grid, the found word as one solid connected shape.
func candidateF() -> Candidate {
    let t: CGFloat = 232, gap: CGFloat = 30, step = t + gap, radius = t * 16 / 60
    func center(_ r: Int, _ c: Int) -> CGPoint { CGPoint(x: S / 2 + CGFloat(c - 1) * step, y: S / 2 + CGFloat(r - 1) * step) }
    // Rising staircase. Avoid S/Z bends here: they look like part of a swastika.
    let path = [(2, 0), (1, 0), (1, 1), (0, 1), (0, 2)]
    var items = [fullBleed(.ground)]
    for r in 0..<3 { for c in 0..<3 where !path.contains(where: { $0 == (r, c) }) {
        let p = center(r, c)
        items.append(Item(path: rrect(CGRect(x: p.x - t / 2, y: p.y - t / 2, width: t, height: t), radius), fill: .tile))
    }}
    // A sharp band, grown by `radius` with round joins, has the same corners as the tiles.
    let band = polyline(path.map { center($0.0, $0.1) })
        .copy(strokingWithWidth: t - 2 * radius, lineCap: .square, lineJoin: .miter, miterLimit: 10)
    items.append(Item(path: band, fill: .ember, stroke: .ember, lineWidth: 2 * radius))
    return Candidate(id: "F", note: "Found word", items: items)
}

// MARK: - Rendering

func makeContext(_ w: Int, _ h: Int) -> CGContext {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: 1, y: -1) // y-down
    ctx.setShouldAntialias(true); ctx.interpolationQuality = .high
    return ctx
}

func draw(_ cand: Candidate, _ v: Variant, in ctx: CGContext) {
    for it in cand.items {
        if let f = it.fill {
            guard let col = color(f, v) else { continue }
            ctx.saveGState(); ctx.setAlpha(it.alpha)
            ctx.addPath(it.path); ctx.setFillColor(col.cg); ctx.fillPath()
            ctx.restoreGState()
        }
        if let s = it.stroke, let col = color(s, v) {
            ctx.saveGState(); ctx.setAlpha(it.alpha)
            ctx.addPath(it.path); ctx.setStrokeColor(col.cg); ctx.setLineWidth(it.lineWidth)
            ctx.setLineCap(it.dash.isEmpty ? .round : .round); ctx.setLineJoin(.round)
            if !it.dash.isEmpty { ctx.setLineDash(phase: 0, lengths: it.dash) }
            ctx.strokePath(); ctx.restoreGState()
        }
    }
}

func render(_ cand: Candidate, _ v: Variant) -> CGImage {
    let ctx = makeContext(Int(S), Int(S))
    draw(cand, v, in: ctx)
    let img = ctx.makeImage()!
    if v == .dark { return img }
    // light and tinted: guarantee opaque output (no alpha channel).
    let opaque = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                           space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    opaque.draw(img, in: CGRect(x: 0, y: 0, width: S, height: S))
    return opaque.makeImage()!
}

func writePNG(_ img: CGImage, _ url: URL) {
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, img, nil)
    precondition(CGImageDestinationFinalize(dest), "write failed: \(url.path)")
}

func svgPathData(_ p: CGPath) -> String {
    var s = ""
    func f(_ x: CGFloat) -> String { String(format: "%.2f", x) }
    p.applyWithBlock { el in
        let e = el.pointee, pts = e.points
        switch e.type {
        case .moveToPoint: s += "M\(f(pts[0].x)) \(f(pts[0].y))"
        case .addLineToPoint: s += "L\(f(pts[0].x)) \(f(pts[0].y))"
        case .addQuadCurveToPoint: s += "Q\(f(pts[0].x)) \(f(pts[0].y)) \(f(pts[1].x)) \(f(pts[1].y))"
        case .addCurveToPoint: s += "C\(f(pts[0].x)) \(f(pts[0].y)) \(f(pts[1].x)) \(f(pts[1].y)) \(f(pts[2].x)) \(f(pts[2].y))"
        case .closeSubpath: s += "Z"
        @unknown default: break
        }
    }
    return s
}

func svg(_ cand: Candidate, _ v: Variant) -> String {
    var out = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1024\" height=\"1024\" viewBox=\"0 0 1024 1024\">\n"
    out += "<!-- WordFinder icon candidate \(cand.id) (\(v.rawValue)): \(cand.note). Generated by make_icon.swift -->\n"
    for it in cand.items {
        let d = svgPathData(it.path)
        if let f = it.fill, let col = color(f, v) {
            out += "<path d=\"\(d)\" fill=\"\(col.svg)\"\(it.alpha < 1 ? " opacity=\"\(it.alpha)\"" : "")/>\n"
        }
        if let s = it.stroke, let col = color(s, v) {
            let dash = it.dash.isEmpty ? "" : " stroke-dasharray=\"\(it.dash.map { String(format: "%.1f", $0) }.joined(separator: " "))\""
            out += "<path d=\"\(d)\" fill=\"none\" stroke=\"\(col.svg)\" stroke-width=\"\(it.lineWidth)\" stroke-linecap=\"round\" stroke-linejoin=\"round\"\(dash)/>\n"
        }
    }
    return out + "</svg>\n"
}

// MARK: - Preview

/// iOS-like continuous squircle (superellipse, n = 5) inscribed in `r`.
func squircle(_ r: CGRect) -> CGPath {
    let p = CGMutablePath(), n = 5.0, steps = 720
    for i in 0...steps {
        let th = Double(i) / Double(steps) * 2 * .pi
        let c = cos(th), s = sin(th)
        let x = pow(abs(c), 2 / n) * (c < 0 ? -1 : 1), y = pow(abs(s), 2 / n) * (s < 0 ? -1 : 1)
        let pt = CGPoint(x: r.midX + CGFloat(x) * r.width / 2, y: r.midY + CGFloat(y) * r.height / 2)
        i == 0 ? p.move(to: pt) : p.addLine(to: pt)
    }
    p.closeSubpath(); return p
}

func preview(_ cands: [Candidate], images: [String: [Variant: CGImage]]) -> CGImage {
    let label = loadFont("Manrope-Variable.ttf", weight: 700, size: 34)
    let small = loadFont("Manrope-Variable.ttf", weight: 600, size: 22)
    let rowH: CGFloat = 1024 + 120, pad: CGFloat = 60
    let big: CGFloat = 1024, mid: CGFloat = 180, tiny: CGFloat = 60
    let W = Int(pad + big + pad + mid + pad + tiny + pad + mid + pad + mid + pad)
    let H = Int(CGFloat(cands.count) * rowH + pad)
    let ctx = makeContext(W, H)
    ctx.setFillColor(RGBA(0x05090E).cg); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
    func put(_ img: CGImage, _ r: CGRect, backdrop: RGBA? = nil, tint: RGBA? = nil) {
        ctx.saveGState()
        ctx.addPath(squircle(r)); ctx.clip()
        if let backdrop { ctx.setFillColor(backdrop.cg); ctx.fill(r) }
        // CGContext.draw is y-up; flip locally.
        ctx.translateBy(x: 0, y: r.minY + r.maxY); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: r)
        if let tint { ctx.setBlendMode(.multiply); ctx.setFillColor(tint.cg); ctx.fill(r) }
        ctx.restoreGState()
    }
    func text(_ s: String, _ f: CTFont, _ at: CGPoint, _ col: RGBA) {
        ctx.saveGState(); ctx.addPath({ var t = CGAffineTransform(translationX: at.x, y: at.y); return textPath(s, font: f).copy(using: &t)! }())
        ctx.setFillColor(col.cg); ctx.fillPath(); ctx.restoreGState()
    }
    for (i, c) in cands.enumerated() {
        let y = pad + CGFloat(i) * rowH + 50
        text("\(c.id): \(c.note)", label, CGPoint(x: pad, y: y - 16), RGBA(0xF2F5F8))
        guard let set = images[c.id] else { continue }
        var x = pad
        put(set[.light]!, CGRect(x: x, y: y, width: big, height: big)); x += big + pad
        text("180 px", small, CGPoint(x: x, y: y + mid + 36), RGBA(0x9AABBF))
        put(set[.light]!, CGRect(x: x, y: y, width: mid, height: mid)); x += mid + pad
        text("60 px", small, CGPoint(x: x, y: y + tiny + 36), RGBA(0x9AABBF))
        put(set[.light]!, CGRect(x: x, y: y, width: tiny, height: tiny)); x += tiny + pad
        text("dark", small, CGPoint(x: x, y: y + mid + 36), RGBA(0x9AABBF))
        put(set[.dark]!, CGRect(x: x, y: y, width: mid, height: mid), backdrop: RGBA(0x1C1C1E)); x += mid + pad
        text("tinted (orange)", small, CGPoint(x: x, y: y + mid + 36), RGBA(0x9AABBF))
        put(set[.tinted]!, CGRect(x: x, y: y, width: mid, height: mid), tint: RGBA(0xF0A040))
        // Home-screen-ish small versions on a wallpaper-like backdrop.
        let wy = y + 300
        let wall = CGRect(x: pad + big + pad, y: wy, width: mid * 3 + tiny + pad * 3, height: 300)
        ctx.saveGState(); ctx.addPath(rrect(wall, 28)); ctx.clip()
        let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [RGBA(0x3A6EA5).cg, RGBA(0xC56B8A).cg] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(grad, start: CGPoint(x: wall.minX, y: wall.minY), end: CGPoint(x: wall.maxX, y: wall.maxY), options: [])
        ctx.restoreGState()
        text("on wallpaper, 120 / 60 px", small, CGPoint(x: wall.minX, y: wall.maxY + 36), RGBA(0x9AABBF))
        put(set[.light]!, CGRect(x: wall.minX + 50, y: wall.minY + 90, width: 120, height: 120))
        put(set[.light]!, CGRect(x: wall.minX + 230, y: wall.minY + 120, width: 60, height: 60))
        put(set[.dark]!, CGRect(x: wall.minX + 350, y: wall.minY + 90, width: 120, height: 120), backdrop: RGBA(0x1C1C1E))
        put(set[.dark]!, CGRect(x: wall.minX + 530, y: wall.minY + 120, width: 60, height: 60), backdrop: RGBA(0x1C1C1E))
    }
    return ctx.makeImage()!
}

/// Compact comparison: one row per candidate, at real Home Screen / Settings sizes.
func comparison(_ rows: [(String, [Variant: CGImage])]) -> CGImage {
    let title = loadFont("Manrope-Variable.ttf", weight: 700, size: 34)
    let small = loadFont("Manrope-Variable.ttf", weight: 600, size: 22)
    let rowH: CGFloat = 400, top: CGFloat = 90
    let ctx = makeContext(1600, Int(top + rowH * CGFloat(rows.count)))
    ctx.setFillColor(RGBA(0xE9EDF2).cg); ctx.fill(CGRect(x: 0, y: 0, width: 1600, height: 4000))
    func text(_ s: String, _ f: CTFont, _ x: CGFloat, _ y: CGFloat) {
        var t = CGAffineTransform(translationX: x, y: y)
        ctx.addPath(textPath(s, font: f).copy(using: &t)!); ctx.setFillColor(RGBA(0x0E1621).cg); ctx.fillPath()
    }
    func put(_ img: CGImage, _ x: CGFloat, _ cy: CGFloat, _ d: CGFloat, backdrop: RGBA? = nil, tint: RGBA? = nil) {
        let r = CGRect(x: x, y: cy - d / 2, width: d, height: d)
        ctx.saveGState(); ctx.addPath(squircle(r)); ctx.clip()
        if let backdrop { ctx.setFillColor(backdrop.cg); ctx.fill(r) }
        ctx.translateBy(x: 0, y: r.minY + r.maxY); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: r)
        if let tint { ctx.setBlendMode(.multiply); ctx.setFillColor(tint.cg); ctx.fill(r) }
        ctx.restoreGState()
    }
    for (s, x) in [("Default", 300), ("Dark", 680), ("Tinted", 910), ("120 px", 1140), ("80 px", 1310), ("40 px", 1450)] as [(String, CGFloat)] {
        text(s, small, x, 56)
    }
    for (i, row) in rows.enumerated() {
        let cy = top + rowH * (CGFloat(i) + 0.5)
        text(row.0, title, 40, cy + 12)
        put(row.1[.light]!, 300, cy, 340)
        put(row.1[.dark]!, 680, cy, 190, backdrop: RGBA(0x1C1C1E))
        put(row.1[.tinted]!, 910, cy, 190, tint: RGBA(0x7FB2FF))
        put(row.1[.light]!, 1140, cy, 120); put(row.1[.light]!, 1310, cy, 80); put(row.1[.light]!, 1450, cy, 40)
    }
    return ctx.makeImage()!
}

// MARK: - Main

// The first set (A, B, C) is kept as it was; pass "all" as the second argument to rewrite it too.
let firstSet = [candidateA(), candidateB(), candidateC()]
let plainSet = [candidateD(), candidateE(), candidateF()]
let writeAll = CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "all"
var images: [String: [Variant: CGImage]] = [:]
for c in firstSet + plainSet {
    for v in Variant.allCases { images[c.id, default: [:]][v] = render(c, v) }
}
for c in writeAll ? firstSet + plainSet : plainSet {
    for v in Variant.allCases {
        writePNG(images[c.id]![v]!, outDir.appendingPathComponent("\(c.id)-\(v.rawValue).png"))
        try! svg(c, v).write(to: outDir.appendingPathComponent("\(c.id)-\(v.rawValue).svg"), atomically: true, encoding: .utf8)
    }
}
if writeAll { writePNG(preview(firstSet, images: images), outDir.appendingPathComponent("preview.png")) }
let rows = [("B: Previous", images["B"]!)] + plainSet.map { ("\($0.id): \($0.note)", images[$0.id]!) }
writePNG(comparison(rows), outDir.appendingPathComponent("comparison.png"))
print("Wrote icons to \(outDir.path)")
