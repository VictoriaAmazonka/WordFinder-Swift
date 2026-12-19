import CoreText
import SwiftUI
import UniformTypeIdentifiers

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

struct Paths {
    /// Repository root, from this file's place in it.
    let root = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../../..").standardizedFileURL

    func raw(_ locale: StoreLocale, _ device: Device, _ shot: Shot) -> URL {
        root.appendingPathComponent("Marketing/\(locale.rawValue)/raw/\(device.rawValue)/\(shot.name).png")
    }

    func final(_ locale: StoreLocale, _ device: Device, _ shot: Shot) -> URL {
        root.appendingPathComponent("Marketing/\(locale.rawValue)/\(device.rawValue)/\(shot.name).png")
    }
}

@main
struct Main {
    @MainActor static func main() throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let command = arguments.first.flatMap { $0.hasPrefix("--") ? nil : $0 } ?? "all"
        guard ["all", "capture", "render"].contains(command) else {
            throw Failure("usage: screenshots [all|capture|render] [--app path/to/WordFinder.app] [--device iPhone-6.3|iPad-13]")
        }
        func value(_ flag: String) -> String? {
            arguments.firstIndex(of: flag).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
        }
        var devices = Device.allCases
        if let name = value("--device") {
            guard let device = Device(rawValue: name) else { throw Failure("Unknown device \(name)") }
            devices = [device]
        }
        let paths = Paths()
        if command != "render" {
            let app = value("--app")
                ?? paths.root.appendingPathComponent("build/marketing/Build/Products/Debug-iphonesimulator/WordFinder.app").path
            guard FileManager.default.fileExists(atPath: app) else { throw Failure("No app at \(app). See Marketing/README.md.") }
            try Capture(app: app, paths: paths, devices: devices).run()
        }
        if command != "capture" { try render(paths, devices) }
    }

    @MainActor private static func render(_ paths: Paths, _ devices: [Device]) throws {
        for font in ["Unbounded-Variable", "Manrope-Variable"] {
            let url = paths.root.appendingPathComponent("WordFinder/Resources/Fonts/\(font).ttf")
            guard CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) else { throw Failure("Can't load \(font)") }
        }
        for locale in StoreLocale.allCases {
            for device in devices {
                for shot in shots {
                    let source = paths.raw(locale, device, shot)
                    guard let screen = NSImage(contentsOf: source) else { throw Failure("Missing \(source.path): run capture first") }
                    let renderer = ImageRenderer(content: Poster(shot: shot, locale: locale, device: device, screen: screen))
                    renderer.scale = 1
                    guard let image = renderer.cgImage else { throw Failure("Can't render \(shot.name)") }
                    try write(image, to: paths.final(locale, device, shot), size: device.size)
                }
            }
        }
        print("Rendered \(shots.count * StoreLocale.allCases.count * devices.count) screenshots in Marketing/")
    }

    /// App Store Connect refuses images with an alpha channel, so the PNG is flattened to opaque sRGB.
    private static func write(_ image: CGImage, to url: URL, size: CGSize) throws {
        guard image.width == Int(size.width), image.height == Int(size.height),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Failure("Wrong size: \(url.path)") }
        context.draw(image, in: CGRect(origin: .zero, size: size))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let flat = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw Failure("Can't write \(url.path)") }
        CGImageDestinationAddImage(destination, flat, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure("Can't write \(url.path)") }
    }
}
