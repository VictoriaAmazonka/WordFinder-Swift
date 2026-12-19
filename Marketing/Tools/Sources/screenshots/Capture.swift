import AppKit

/// Runs the DEBUG app in two dedicated simulators and saves each screen to `Marketing/<language>/raw/<device>/`.
struct Capture {
    let app: String
    let paths: Paths
    var devices = Device.allCases

    private static let bundleId = "com.seniuk.wordfinder"

    func run() throws {
        for device in devices {
            let id = try simulator(for: device)
            defer { _ = try? simctl("shutdown", id) }
            for locale in StoreLocale.allCases {
                try boot(id, locale)
                _ = try simctl("install", id, app)
                // Fills My words and category progress (stays in this simulator's database).
                try launch(id, locale, ["-wfScreen", "words", "-wfWords", "demo", "-IsPro", "<true/>"])
                for shot in shots {
                    let word = shot.copy[locale]?.word.map { ["-wfWord", $0] } ?? []
                    try launch(id, locale, shot.arguments + word)
                    let file = paths.raw(locale, device, shot)
                    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    _ = try simctl("io", id, "screenshot", file.path)
                    guard Self.isDrawn(file) else { throw Failure("Blank screen: \(file.path)") }
                    print("captured \(locale.rawValue) \(device.rawValue) \(shot.name)")
                }
            }
        }
    }

    /// Reuses the marketing simulator or creates it on the newest runtime that supports the device.
    private func simulator(for device: Device) throws -> String {
        let list = try simctl("list", "devices", "available")
        if let line = list.split(separator: "\n").first(where: { $0.contains("\(device.simulatorName) (") }),
           let id = line.firstMatch(of: /[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}/) {
            return String(id.output.0)
        }
        return try simctl("create", device.simulatorName, device.simulatorType)
    }

    /// The status bar takes its language from the system, so the simulator restarts for each language.
    private func boot(_ id: String, _ locale: StoreLocale) throws {
        _ = try? simctl("boot", id)
        _ = try simctl("bootstatus", id)
        _ = try simctl("spawn", id, "defaults", "write", "-g", "AppleLanguages", "-array", locale.systemLanguage)
        _ = try simctl("spawn", id, "defaults", "write", "-g", "AppleLocale", locale.systemLocale)
        _ = try simctl("shutdown", id)
        _ = try simctl("boot", id)
        _ = try simctl("bootstatus", id)
        _ = try simctl("status_bar", id, "override", "--time", "9:41", "--batteryState", "charged", "--batteryLevel", "100",
                       "--wifiBars", "3", "--cellularBars", "4")
    }

    private func launch(_ id: String, _ locale: StoreLocale, _ arguments: [String]) throws {
        _ = try simctl(["launch", "--terminate-running-process", id, Self.bundleId, "-IsFirstGame", "<false/>"]
            + locale.launchArguments + arguments)
        // A freshly booted simulator can need much longer than usual to show the first screen.
        let probe = FileManager.default.temporaryDirectory.appendingPathComponent("wordfinder-probe-\(id).png")
        defer { try? FileManager.default.removeItem(at: probe) }
        let deadline = Date().addingTimeInterval(120)
        repeat {
            guard Date() < deadline else { throw Failure("The app did not draw its screen: \(arguments.joined(separator: " "))") }
            Thread.sleep(forTimeInterval: 1)
            _ = try simctl("io", id, "screenshot", probe.path)
        } while !Self.isDrawn(probe)
        Thread.sleep(forTimeInterval: 5) // entrance animations
    }

    /// True once the left edge shows the app's background (`Ink.background`) instead of the white launch screen or a fade.
    private static func isDrawn(_ file: URL) -> Bool {
        guard let data = try? Data(contentsOf: file), let image = NSBitmapImageRep(data: data) else { return false }
        return [0.3, 0.5, 0.7].allSatisfy { y in
            guard let color = image.colorAt(x: 8, y: Int(Double(image.pixelsHigh) * y)) else { return false }
            return abs(color.redComponent - 14 / 255) < 0.03 && abs(color.greenComponent - 22 / 255) < 0.03
                && abs(color.blueComponent - 33 / 255) < 0.03
        }
    }

    private func simctl(_ arguments: String...) throws -> String { try simctl(arguments) }

    private func simctl(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["simctl"] + arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure("simctl \(arguments.joined(separator: " ")) failed") }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
