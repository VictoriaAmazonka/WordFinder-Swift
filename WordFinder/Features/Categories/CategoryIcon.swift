import Foundation

/// SF Symbols of the "Set up a game" screen. Categories are keyed by their stable id
/// (`Content/categories.csv`); one that arrives with a newer word pack gets the fallback tag.
enum CategoryIcon {
    static let allWords = "shuffle"
    static let more = "crown.fill"
    static let fallback = "tag.fill"

    static let symbols: [Int: String] = [
        1: "music.note",
        2: "puzzlepiece.fill",
        4: "carrot.fill",
        5: "basket.fill",
        6: "guitars.fill",
        7: "airplane",
        8: "tree.fill",
        9: "house.fill",
        12: "building.2.fill",
        13: "wrench.and.screwdriver.fill",
        14: "car.fill",
        15: "books.vertical.fill",
        16: "figure.run",
        17: "globe.europe.africa.fill",
        18: "fork.knife",
        19: "frying.pan.fill",
        20: "desktopcomputer",
        21: "theatermasks.fill",
        22: "tram.fill",
        23: "cloud.sun.fill",
        24: "pawprint.fill",
        25: "paintpalette.fill",
        26: "tshirt.fill",
        27: "graduationcap.fill",
        29: "mappin.and.ellipse",
        30: "atom",
        31: "moon.stars.fill",
        32: "heart.fill",
        33: "scroll.fill",
        34: "banknote.fill",
        35: "wand.and.stars",
        36: "face.smiling",
        37: "person.3.fill",
    ]

    static func symbol(for categoryId: Int) -> String { symbols[categoryId] ?? fallback }
}

extension Complexity {
    /// Easy drifts like a leaf, Medium burns, Hard strikes (see `SetupIconIdle`).
    var symbol: String {
        switch self {
        case .easy: "leaf.fill"
        case .medium: "flame.fill"
        case .hard: "bolt.fill"
        }
    }
}
