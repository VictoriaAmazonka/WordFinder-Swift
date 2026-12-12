import Foundation

/// A letter placed on the board by `WordFitter`.
struct PlacedLetter: Equatable, Sendable {
    var character: String
    /// True for letters of the word the player must find.
    var isMain: Bool = false
    /// Position of the letter in the target word (only meaningful when `isMain`).
    var letterIndex: Int = 0
}

/// Square grid with whole-table shifts. Port of `TableService`.
struct LetterGrid: Sendable {
    let size: Int
    private var cells: [PlacedLetter?]

    init(size: Int) {
        self.size = size
        cells = Array(repeating: nil, count: size * size)
    }

    subscript(row: Int, col: Int) -> PlacedLetter? {
        get { cells[row * size + col] }
        set { cells[row * size + col] = newValue }
    }

    /// Row-major list of all cells.
    var flattened: [PlacedLetter?] { cells }

    mutating func clear() {
        cells = Array(repeating: nil, count: size * size)
    }

    func canShiftRight() -> Bool { (0..<size).allSatisfy { self[$0, size - 1] == nil } }
    func canShiftLeft() -> Bool { (0..<size).allSatisfy { self[$0, 0] == nil } }
    func canShiftUp() -> Bool { (0..<size).allSatisfy { self[0, $0] == nil } }
    func canShiftDown() -> Bool { (0..<size).allSatisfy { self[size - 1, $0] == nil } }

    mutating func shiftRight() {
        for r in 0..<size {
            let last = self[r, size - 1]
            for c in stride(from: size - 1, to: 0, by: -1) { self[r, c] = self[r, c - 1] }
            self[r, 0] = last
        }
    }

    mutating func shiftLeft() {
        for r in 0..<size {
            let first = self[r, 0]
            for c in 0..<(size - 1) { self[r, c] = self[r, c + 1] }
            self[r, size - 1] = first
        }
    }

    mutating func shiftUp() {
        for c in 0..<size {
            let first = self[0, c]
            for r in 0..<(size - 1) { self[r, c] = self[r + 1, c] }
            self[size - 1, c] = first
        }
    }

    mutating func shiftDown() {
        for c in 0..<size {
            let last = self[size - 1, c]
            for r in stride(from: size - 1, to: 0, by: -1) { self[r, c] = self[r - 1, c] }
            self[0, c] = last
        }
    }
}
