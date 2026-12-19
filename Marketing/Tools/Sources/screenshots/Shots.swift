import SwiftUI

// What goes on each screenshot: edit captions and their order here.

enum StoreLocale: String, CaseIterable {
    case en, uk

    /// Launch arguments that switch the app and its word language.
    var launchArguments: [String] {
        switch self {
        case .en: ["-Language", "0", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        case .uk: ["-Language", "1", "-AppleLanguages", "(uk)", "-AppleLocale", "uk_UA"]
        }
    }

    var systemLanguage: String { self == .en ? "en-US" : "uk-UA" }
    var systemLocale: String { self == .en ? "en_US" : "uk_UA" }
}

enum Device: String, CaseIterable {
    case iPhone = "iPhone-6.3"
    case iPad = "iPad-13"

    /// The only two devices used: both give a size App Store Connect accepts without scaling.
    var simulatorType: String {
        switch self {
        case .iPhone: "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"
        case .iPad: "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB"
        }
    }

    var simulatorName: String { "WordFinder Marketing \(rawValue)" }

    var size: CGSize {
        switch self {
        case .iPhone: CGSize(width: 1206, height: 2622)
        case .iPad: CGSize(width: 2064, height: 2752)
        }
    }
}

struct Copy {
    /// Lines of the headline; the one at `accentLine` takes the accent color.
    let headline: [String]
    let accentLine: Int
    let subtitle: String
    /// The word dealt on game screens.
    var word: String?
    /// Letters on the floating tiles.
    let tiles: [String]
}

struct Shot {
    let name: String
    let arguments: [String]
    let accent: Color
    /// Part of the iPad screen to show as a panel (unit coordinates), for pages that leave the lower half empty.
    var iPadCrop: CGRect?
    /// The screen shows something only Premium has (App Review guideline 2.3.2 asks to say so).
    var showsPremium = false
    let copy: [StoreLocale: Copy]
}

private let premium = ["-IsPro", "<true/>"] // also keeps the ad SDK and its consent form off

/// Clue, answer, board and buttons on the iPad game screen.
private let gameCrop = CGRect(x: 0.155, y: 0.195, width: 0.69, height: 0.685)

let shots: [Shot] = [
    Shot(name: "01-game", arguments: ["-wfScreen", "game", "-wfGameState", "midWord"] + premium, accent: Palette.ember,
         iPadCrop: gameCrop,
         copy: [
            .en: Copy(headline: ["Read the clue.", "Find the word."], accentLine: 1,
                      subtitle: "Connect the letters hidden in the grid", word: "butterfly", tiles: ["W", "O", "R", "D"]),
            .uk: Copy(headline: ["Читайте опис.", "Знаходьте слово."], accentLine: 1,
                      subtitle: "З’єднуйте літери, сховані на полі", word: "метелик", tiles: ["С", "Л", "І", "В"]),
         ]),
    Shot(name: "02-solved", arguments: ["-wfScreen", "game", "-wfGameState", "solved"] + premium, accent: Palette.success,
         iPadCrop: gameCrop,
         copy: [
            .en: Copy(headline: ["Spot it.", "Solve it!"], accentLine: 1,
                      subtitle: "That aha moment, word after word", word: "chocolate", tiles: ["A", "H", "A", "!"]),
            .uk: Copy(headline: ["Помітили?", "Розгадали!"], accentLine: 1,
                      subtitle: "Радість відкриття з кожним словом", word: "веселка", tiles: ["О", "Г", "О", "!"]),
         ]),
    Shot(name: "03-daily", arguments: ["-wfScreen", "daily", "-wfDaily", "streak"] + premium, accent: Palette.ember,
         iPadCrop: CGRect(x: 0.155, y: 0.02, width: 0.69, height: 0.50), showsPremium: true,
         copy: [
            .en: Copy(headline: ["Five words.", "Every day."], accentLine: 1,
                      subtitle: "Play the Daily Challenge and grow your streak", tiles: ["D", "A", "Y", "5"]),
            .uk: Copy(headline: ["П’ять слів.", "Щодня."], accentLine: 1,
                      subtitle: "Проходьте виклик дня і продовжуйте серію", tiles: ["Д", "Е", "Н", "Ь"]),
         ]),
    Shot(name: "04-categories", arguments: ["-wfScreen", "categories"] + premium, accent: Palette.gold, showsPremium: true,
         copy: [
            .en: Copy(headline: ["2,500+ words.", "33 categories."], accentLine: 1,
                      subtitle: "Choose your topic, grid and difficulty", tiles: ["A", "B", "C", "?"]),
            .uk: Copy(headline: ["2500+ слів.", "33 категорії."], accentLine: 1,
                      subtitle: "Обирайте тему, поле та складність", tiles: ["А", "Б", "В", "Ґ"]),
         ]),
    Shot(name: "05-hint", arguments: ["-wfScreen", "game", "-wfGameState", "hint"] + premium, accent: Palette.teal,
         iPadCrop: gameCrop,
         copy: [
            .en: Copy(headline: ["Stuck?", "Take a hint."], accentLine: 1,
                      subtitle: "Each one reveals the next letter", word: "telescope", tiles: ["H", "I", "N", "T"]),
            .uk: Copy(headline: ["Важко?", "Є підказка."], accentLine: 1,
                      subtitle: "Кожна відкриває наступну літеру", word: "телескоп", tiles: ["Щ", "О", "Ж", "?"]),
         ]),
    Shot(name: "06-modes", arguments: ["-wfScreen", "home", "-wfDaily", "fresh"] + premium, accent: Palette.ember,
         iPadCrop: CGRect(x: 0.155, y: 0.02, width: 0.69, height: 0.50),
         copy: [
            .en: Copy(headline: ["Race the clock", "or just relax."], accentLine: 1,
                      subtitle: "2, 5 or 10 minutes, or Zen with no timer", tiles: ["Z", "E", "N", "2"]),
            .uk: Copy(headline: ["На час", "чи без поспіху."], accentLine: 1,
                      subtitle: "2, 5 або 10 хвилин чи Дзен без таймера", tiles: ["Г", "Р", "А", "2"]),
         ]),
    Shot(name: "07-words", arguments: ["-wfScreen", "words"] + premium, accent: Palette.success,
         copy: [
            .en: Copy(headline: ["Every word", "you find, saved."], accentLine: 1,
                      subtitle: "Look up meanings and review the ones you missed", tiles: ["N", "E", "W", "!"]),
            .uk: Copy(headline: ["Усі ваші слова", "в одному місці."], accentLine: 1,
                      subtitle: "Дивіться значення й повторюйте пропущені", tiles: ["М", "О", "В", "А"]),
         ]),
]

func premiumNote(_ locale: StoreLocale) -> String {
    locale == .en ? "Some features require a one-time Premium purchase" : "Деякі функції потребують разової покупки Преміум"
}

enum Palette {
    static let background = Color(hex: 0x0E1621)
    static let tile = Color(hex: 0x24354A)
    static let text = Color(hex: 0xF2F5F8)
    static let muted = Color(hex: 0xB4C2D2)
    static let ember = Color(hex: 0xFF8F5E)
    static let teal = Color(hex: 0x5CC6D6)
    static let gold = Color(hex: 0xFFC857)
    static let success = Color(hex: 0x5BD69B)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
