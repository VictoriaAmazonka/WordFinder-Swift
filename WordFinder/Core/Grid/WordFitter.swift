import Foundation

struct Direction: OptionSet, Sendable {
    let rawValue: Int
    static let left = Direction(rawValue: 1)
    static let up = Direction(rawValue: 2)
    static let right = Direction(rawValue: 4)
    static let down = Direction(rawValue: 8)
    static let any: Direction = [.left, .up, .right, .down]

    static let ordered: [Direction] = [.left, .up, .right, .down]
}

/// Places the target word as a connected path on the grid, adds "noise" words and fills the
/// rest with random letters. Port of the MAUI `WordFitter`, with these bugs fixed:
/// - the random direction can now be the last allowed one (the upper bound was exclusive);
/// - a blocked step now retries the remaining directions (the mask was always cleared);
/// - a word can now start in the last row or column;
/// - the fallback layout cannot run off the grid for long words.
/// The random generator is injectable, so boards are reproducible in tests (and later for duels).
struct WordFitter<RNG: RandomNumberGenerator> {
    let gridSize: Int
    private(set) var grid: LetterGrid
    private var rng: RNG
    private var row = -1
    private var col = -1

    init(gridSize: Int = 5, rng: RNG) {
        self.gridSize = gridSize
        self.grid = LetterGrid(size: gridSize)
        self.rng = rng
    }

    mutating func reset() {
        grid.clear()
        row = -1
        col = -1
    }

    /// Row-major list of all letters. Call after `fillBlanks`.
    func flush() -> [PlacedLetter] {
        grid.flattened.map { $0 ?? PlacedLetter(character: "") }
    }

    /// Tries up to 50 random layouts. Returns false if none fitted.
    @discardableResult
    mutating func fitWord(_ word: String) -> Bool {
        let letters = Self.letters(of: word)
        guard !letters.isEmpty, letters.count <= gridSize * gridSize else { return false }

        for _ in 0..<50 {
            reset()
            var success = true
            for (index, letter) in letters.enumerated() {
                guard moveCursor(letterIndex: index, allowed: .any, shiftAllowed: true) else {
                    success = false
                    break
                }
                grid[row, col] = PlacedLetter(character: letter, isMain: true, letterIndex: index)
            }
            if success { return true }
        }
        reset()
        return false
    }

    /// Snake layout used when random placement fails.
    mutating func fitWordFallback(_ word: String) {
        reset()
        let letters = Self.letters(of: word).prefix(gridSize * gridSize)
        // Start one cell in, like the MAUI app, unless the word needs the whole grid.
        let capacityFromOne = (gridSize - 1) + gridSize * (gridSize - 2)
        var r = letters.count <= capacityFromOne ? 1 : 0
        var c = r
        var step = 1
        for (index, letter) in letters.enumerated() {
            grid[r, c] = PlacedLetter(character: letter, isMain: true, letterIndex: index)
            c += step
            if c == gridSize {
                r += 1; c = gridSize - 1; step = -1
            } else if c == -1 {
                r += 1; c = 0; step = 1
            }
        }
        row = r
        col = c
    }

    /// Writes a decoy word starting at the first empty cell. It never moves the target word.
    mutating func fitSecondaryWord(_ word: String) {
        guard let start = firstBlankCell() else { return }
        row = start.row
        col = start.col
        for (index, letter) in Self.letters(of: word).enumerated() {
            grid[row, col] = PlacedLetter(character: letter)
            guard moveCursor(letterIndex: index + 1, allowed: [.right, .up, .down], shiftAllowed: false) else { break }
        }
    }

    mutating func fillBlanks(language: Language) {
        let alphabet = language.alphabet
        for r in 0..<gridSize {
            for c in 0..<gridSize where grid[r, c] == nil {
                grid[r, c] = PlacedLetter(character: alphabet.randomElement(using: &rng)!)
            }
        }
    }

    // MARK: - Private

    static func letters(of word: String) -> [String] {
        word.map { String($0).uppercased() }
    }

    private func firstBlankCell() -> (row: Int, col: Int)? {
        for r in 0..<gridSize {
            for c in 0..<gridSize where grid[r, c] == nil { return (r, c) }
        }
        return nil
    }

    private mutating func randomDirection(from allowed: Direction) -> Direction {
        let options = Direction.ordered.filter { allowed.contains($0) }
        return options.randomElement(using: &rng)!
    }

    /// Moves the cursor to a free neighbouring cell. Returns false if no allowed direction works.
    private mutating func moveCursor(letterIndex: Int, allowed: Direction, shiftAllowed: Bool) -> Bool {
        if row < 0 || col < 0 {
            row = Int.random(in: 0..<gridSize, using: &rng)
            col = Int.random(in: 0..<gridSize, using: &rng)
            return true
        }

        var remaining = allowed
        var isFirstTry = true
        while !remaining.isEmpty {
            // The second letter goes right first, so the start of the word reads naturally.
            let direction: Direction = (isFirstTry && letterIndex == 1 && remaining.contains(.right))
                ? .right
                : randomDirection(from: remaining)
            isFirstTry = false

            switch direction {
            case .left:
                if col == 0 && grid.canShiftRight() {
                    guard shiftAllowed else { return false }
                    grid.shiftRight(); col += 1
                }
                if col > 0 && grid[row, col - 1] == nil { col -= 1 }
            case .up:
                if row == 0 && grid.canShiftDown() {
                    guard shiftAllowed else { return false }
                    grid.shiftDown(); row += 1
                }
                if row > 0 && grid[row - 1, col] == nil { row -= 1 }
            case .right:
                if col == gridSize - 1 && grid.canShiftLeft() {
                    guard shiftAllowed else { return false }
                    grid.shiftLeft(); col -= 1
                }
                if col < gridSize - 1 && grid[row, col + 1] == nil { col += 1 }
            default: // .down
                if row == gridSize - 1 && grid.canShiftUp() {
                    guard shiftAllowed else { return false }
                    grid.shiftUp(); row -= 1
                }
                if row < gridSize - 1 && grid[row + 1, col] == nil { row += 1 }
            }

            if grid[row, col] == nil { return true }
            remaining.remove(direction)
        }
        return false
    }
}

extension WordFitter {
    /// Builds a full board: target word, up to `noise` decoy words, random letters.
    static func makeBoard(target: String, noise: [String], language: Language, gridSize: Int = 5, rng: RNG) -> [PlacedLetter] {
        var fitter = WordFitter(gridSize: gridSize, rng: rng)
        if !fitter.fitWord(target) {
            fitter.fitWordFallback(target)
        }
        for word in noise where word.caseInsensitiveCompare(target) != .orderedSame {
            fitter.fitSecondaryWord(word)
        }
        fitter.fillBlanks(language: language)
        return fitter.flush()
    }
}

/// Small deterministic generator for tests and seeded boards.
struct SplitMix64: RandomNumberGenerator, Sendable {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
