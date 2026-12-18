import Foundation

/// Board size: 4×4, 5×5 (the classic board) or 6×6.
enum GridSize: Int, CaseIterable, Sendable {
    case small = 4
    case regular = 5
    case large = 6

    /// Tiles per side.
    var side: Int { rawValue }
    var cellCount: Int { rawValue * rawValue }
    /// Longest word dealt on this board. 5×5 and 6×6 allow a path through every tile; 4×4 stops at 10 letters,
    /// because a longer word fills most of the 16 tiles and leaves no puzzle.
    var maxWordLength: Int { self == .small ? 10 : cellCount }
}

extension Complexity: CaseIterable {
    static let allCases: [Complexity] = [.easy, .medium, .hard]
}

/// What the player chose on the Categories & difficulty screen. Applies to every Quick play game.
struct GameSetup: Equatable, Hashable, Sendable {
    /// The chosen categories, mixed. Empty = all words (every category).
    var categoryIds: Set<Int>
    var difficulty: Complexity
    var grid: GridSize

    /// New players (and players whose choice is locked again) start here.
    static let standard = GameSetup(categoryIds: [], difficulty: .medium, grid: .regular)
}

/// Which setup options are Premium. One Premium purchase unlocks all of them.
/// Free: Easy and Medium, the 5×5 grid, "All words" and the categories marked free in
/// `Content/categories.csv` (`IsFree`, the 5 that hold most of the 200 free words).
struct SetupLocks: Sendable {
    let isPro: Bool
    /// Category ids open to free players.
    let freeCategoryIds: Set<Int>

    static let freeDifficulties: Set<Complexity> = [.easy, .medium]
    static let freeGrids: Set<GridSize> = [.regular]

    func isLocked(_ difficulty: Complexity) -> Bool {
        !isPro && !Self.freeDifficulties.contains(difficulty)
    }

    func isLocked(_ grid: GridSize) -> Bool {
        !isPro && !Self.freeGrids.contains(grid)
    }

    /// `nil` (all words) is never locked.
    func isLocked(categoryId: Int?) -> Bool {
        guard let categoryId, !isPro else { return false }
        return !freeCategoryIds.contains(categoryId)
    }

    /// The stored setup with every option the player can no longer use (e.g. after a refund)
    /// put back to the standard one.
    func effective(_ setup: GameSetup) -> GameSetup {
        var result = setup
        if isLocked(setup.difficulty) { result.difficulty = GameSetup.standard.difficulty }
        if isLocked(setup.grid) { result.grid = GameSetup.standard.grid }
        result.categoryIds = setup.categoryIds.filter { !isLocked(categoryId: $0) }
        return result
    }
}

/// Which words may be dealt. Retired words never are (the repository always excludes them).
struct WordFilter: Equatable, Hashable, Sendable {
    var includePro: Bool
    /// Empty = every category.
    var categoryIds: Set<Int> = []
    var complexity: Complexity? = nil
    /// Longest word that fits the board.
    var maxLength: Int = GridSize.regular.maxWordLength

    init(includePro: Bool, categoryIds: Set<Int> = [], complexity: Complexity? = nil,
         maxLength: Int = GridSize.regular.maxWordLength) {
        self.includePro = includePro
        self.categoryIds = categoryIds
        self.complexity = complexity
        self.maxLength = maxLength
    }

    init(setup: GameSetup, includePro: Bool) {
        self.init(includePro: includePro, categoryIds: setup.categoryIds, complexity: setup.difficulty,
                  maxLength: setup.grid.maxWordLength)
    }

    /// The order in which the filter widens when its words run out: the exact choice, then any
    /// difficulty in the chosen categories (the category is the stronger choice), then the chosen
    /// difficulty in every category, then every word that fits the board. Premium access and the
    /// board size never widen.
    var fallbacks: [WordFilter] {
        var anyDifficulty = self
        anyDifficulty.complexity = nil
        var anyCategory = self
        anyCategory.categoryIds = []
        var anything = anyCategory
        anything.complexity = nil
        var result: [WordFilter] = []
        for filter in [self, anyDifficulty, anyCategory, anything] where !result.contains(filter) {
            result.append(filter)
        }
        return result
    }
}
