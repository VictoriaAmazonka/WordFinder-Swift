import Foundation
import Testing
import UIKit
@testable import WordFinder

/// Phase 5: Premium locks, the stored setup, word-filter fallbacks and grid sizes in the engine.
struct GameSetupTests {
    private let freeIds: Set<Int> = [5, 8, 9, 18, 24]

    private func makeDefaults() -> UserDefaults {
        let name = "GameSetupTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    // MARK: Icons

    @Test func everyCategoryHasItsOwnIconAndEverySymbolExists() throws {
        let csv = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Content/categories.csv")
        let ids = try String(contentsOf: csv, encoding: .utf8).split(whereSeparator: \.isNewline).dropFirst()
            .compactMap { $0.split(separator: ",").first.flatMap { Int($0) } }
        #expect(!ids.isEmpty)
        #expect(Set(ids) == Set(CategoryIcon.symbols.keys))
        #expect(Set(CategoryIcon.symbols.values).count == CategoryIcon.symbols.count)
        let symbols = Array(CategoryIcon.symbols.values) + Complexity.allCases.map(\.symbol)
            + [CategoryIcon.allWords, CategoryIcon.more, CategoryIcon.fallback]
        for symbol in symbols {
            #expect(UIImage(systemName: symbol) != nil, "\(symbol)")
        }
    }

    // MARK: Locks

    @Test func freePlayersGetEasyMediumFiveByFiveAndTheFreeCategories() {
        let locks = SetupLocks(isPro: false, freeCategoryIds: freeIds)
        #expect(!locks.isLocked(Complexity.easy) && !locks.isLocked(Complexity.medium))
        #expect(locks.isLocked(Complexity.hard))
        #expect(!locks.isLocked(GridSize.regular))
        #expect(locks.isLocked(GridSize.small) && locks.isLocked(GridSize.large))
        #expect(!locks.isLocked(categoryId: nil), "All words is free")
        for id in freeIds { #expect(!locks.isLocked(categoryId: id)) }
        #expect(locks.isLocked(categoryId: 1) && locks.isLocked(categoryId: 31))
    }

    @Test func premiumUnlocksEverything() {
        let locks = SetupLocks(isPro: true, freeCategoryIds: freeIds)
        #expect(Complexity.allCases.allSatisfy { !locks.isLocked($0) })
        #expect(GridSize.allCases.allSatisfy { !locks.isLocked($0) })
        #expect(!locks.isLocked(categoryId: 31))
    }

    @Test func lockedChoicesFallBackToTheStandardSetup() {
        let stored = GameSetup(categoryIds: [31], difficulty: .hard, grid: .large)
        #expect(SetupLocks(isPro: true, freeCategoryIds: freeIds).effective(stored) == stored)
        // After a refund: every Premium option goes back to the standard one.
        #expect(SetupLocks(isPro: false, freeCategoryIds: freeIds).effective(stored) == .standard)
        let free = GameSetup(categoryIds: [24], difficulty: .easy, grid: .regular)
        #expect(SetupLocks(isPro: false, freeCategoryIds: freeIds).effective(free) == free)
    }

    @Test func lockedOptionsOpenTheirPaywallSources() {
        #expect(LockedOption.difficulty(.hard).paywallSource == .lockedDifficulty)
        #expect(LockedOption.grid(.small).paywallSource == .lockedGrid)
        #expect(LockedOption.category(31).paywallSource == .lockedCategory)
        #expect(LockedOption.category(nil).paywallSource == .lockedCategory)

        let triggers = PaywallTriggers(defaults: makeDefaults(), isPro: { false })
        for option in [LockedOption.difficulty(.hard), .grid(.large), .category(1), .category(nil)] {
            #expect(triggers.lockedContent(option.paywallSource) == option.paywallSource)
        }
        let premium = PaywallTriggers(defaults: makeDefaults(), isPro: { true })
        #expect(premium.lockedContent(.lockedGrid) == nil)
    }

    @Test func analyticsEventsCarryTheSetup() {
        let setup = GameSetup(categoryIds: [13], difficulty: .medium, grid: .small)
        #expect(AnalyticsEvent.gameSetup(setup).name == "game_setup")
        #expect(AnalyticsEvent.gameSetup(setup).firebaseParameters ==
                ["category": .int(13), "difficulty": .string("medium"), "grid": .int(4)])
        #expect(AnalyticsEvent.gameSetup(.standard).parameters == ["category": "all", "difficulty": "medium", "grid": "5"])
        let mix = GameSetup(categoryIds: [5, 24], difficulty: .easy, grid: .regular)
        #expect(AnalyticsEvent.gameSetup(mix).parameters == ["category": "multiple", "difficulty": "easy", "grid": "5"])
        let tap = AnalyticsEvent.lockedOptionTapped(.grid(.large))
        #expect(tap.name == "locked_option_tapped")
        #expect(tap.parameters == ["kind": "grid", "value": "6x6"])
        #expect(AnalyticsEvent.lockedOptionTapped(.category(nil)).parameters == ["kind": "category", "value": "more"])
    }

    // MARK: Stored setup

    @Test func newPlayersStartWithTheStandardSetup() {
        let settings = AppSettings(defaults: makeDefaults(), preferredLocalization: "en")
        #expect(settings.gameSetup == .standard)
        #expect(settings.gameSetup == GameSetup(categoryIds: [], difficulty: .medium, grid: .regular))
        #expect(settings.lastMode == .timed(minutes: 2))
    }

    @Test func theSetupIsStoredUnderItsOwnKeys() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults, preferredLocalization: "en")
        settings.gameSetup = GameSetup(categoryIds: [24], difficulty: .hard, grid: .large)
        settings.lastMode = .freeplay
        #expect(defaults.integer(forKey: "GameSetup.Category") == 24)
        #expect(defaults.integer(forKey: "GameSetup.Difficulty") == 2)
        #expect(defaults.integer(forKey: "GameSetup.Grid") == 6)
        #expect(defaults.integer(forKey: "GameSetup.LastMode") == -1)

        let reloaded = AppSettings(defaults: defaults, preferredLocalization: "en")
        #expect(reloaded.gameSetup == GameSetup(categoryIds: [24], difficulty: .hard, grid: .large))
        #expect(reloaded.lastMode == .freeplay)

        reloaded.gameSetup.categoryIds = []
        #expect(defaults.object(forKey: "GameSetup.Category") == nil)
        #expect(AppSettings(defaults: defaults, preferredLocalization: "en").gameSetup.categoryIds.isEmpty)
    }

    @Test func severalCategoriesAreStoredTogether() {
        let defaults = makeDefaults()
        func reload() -> AppSettings { AppSettings(defaults: defaults, preferredLocalization: "en") }
        // A single choice stored by an earlier version still loads.
        defaults.set(24, forKey: "GameSetup.Category")
        let settings = reload()
        #expect(settings.gameSetup.categoryIds == [24])

        settings.gameSetup.categoryIds.insert(5)
        #expect(defaults.array(forKey: "GameSetup.Categories") as? [Int] == [5, 24])
        #expect(defaults.object(forKey: "GameSetup.Category") == nil)
        #expect(reload().gameSetup.categoryIds == [5, 24])

        settings.gameSetup.categoryIds = [5]
        #expect(defaults.object(forKey: "GameSetup.Categories") == nil)
        #expect(reload().gameSetup.categoryIds == [5])

        settings.gameSetup.categoryIds = []
        #expect(reload().gameSetup.categoryIds.isEmpty)
    }

    @Test func onlyLockedCategoriesAreDroppedFromAMix() {
        let mix = GameSetup(categoryIds: [5, 24, 31], difficulty: .easy, grid: .regular)
        #expect(SetupLocks(isPro: false, freeCategoryIds: freeIds).effective(mix).categoryIds == [5, 24])
        #expect(SetupLocks(isPro: true, freeCategoryIds: freeIds).effective(mix) == mix)
    }

    @Test func unknownStoredValuesReadAsStandard() {
        let defaults = makeDefaults()
        defaults.set(9, forKey: "GameSetup.Difficulty")
        defaults.set(7, forKey: "GameSetup.Grid")
        #expect(AppSettings(defaults: defaults, preferredLocalization: "en").gameSetup == .standard)
    }

    // MARK: Filter

    @Test func filterWidensDifficultyFirstThenCategory() {
        let filter = WordFilter(includePro: false, categoryIds: [5], complexity: .medium, maxLength: 16)
        #expect(filter.fallbacks == [
            filter,
            WordFilter(includePro: false, categoryIds: [5], complexity: nil, maxLength: 16),
            WordFilter(includePro: false, categoryIds: [], complexity: .medium, maxLength: 16),
            WordFilter(includePro: false, categoryIds: [], complexity: nil, maxLength: 16),
        ])
        // Premium access and the board size never widen; duplicates are dropped.
        #expect(filter.fallbacks.allSatisfy { !$0.includePro && $0.maxLength == 16 })
        #expect(WordFilter(includePro: true).fallbacks == [WordFilter(includePro: true)])
    }

    @Test func boardSizeLimitsTheWordLength() {
        #expect(GridSize.small.maxWordLength == 10)
        #expect(GridSize.regular.maxWordLength == 25)
        #expect(GridSize.large.maxWordLength == 36)
        #expect(WordFilter(setup: GameSetup(categoryIds: [3], difficulty: .easy, grid: .small), includePro: true)
                == WordFilter(includePro: true, categoryIds: [3], complexity: .easy, maxLength: 10))
    }

    // MARK: Engine

    private func makeEngine(_ data: FakeData, setup: GameSetup, isPro: Bool = true) -> GameEngine {
        var seed: UInt64 = 100
        return GameEngine(
            data: data,
            hints: HintPolicy(defaults: makeDefaults(), isPro: { isPro }),
            timer: GameTimer(tickInterval: .seconds(3600)),
            isPro: { isPro },
            setup: setup,
            makeBoard: { target, noise, language, size in
                seed += 1
                return WordFitter.makeBoard(target: target, noise: noise, language: language, gridSize: size,
                                            rng: SplitMix64(seed: seed))
            })
    }

    @Test(arguments: GridSize.allCases)
    func everyGridSizePlays(grid: GridSize) {
        let data = FakeData(["beat", "lyrics", "harmony", "orchestra"])
        let engine = makeEngine(data, setup: GameSetup(categoryIds: [], difficulty: .easy, grid: grid))
        engine.start(mode: .freeplay)
        #expect(engine.gridSize == grid.side)
        for _ in 0..<4 {
            #expect(engine.tiles.count == grid.cellCount)
            let path = engine.answerPath
            #expect(zip(path, path.dropFirst()).allSatisfy { GameEngine.areAdjacent($0, $1, size: grid.side) })
            let before = engine.score
            engine.selectPath(path)
            #expect(engine.score == before + 1)
        }
    }

    @Test func adjacencyFollowsTheBoardSize() {
        // 6×6: 5 is the end of the first row, 6 starts the second.
        #expect(!GameEngine.areAdjacent(5, 6, size: 6))
        #expect(GameEngine.areAdjacent(5, 11, size: 6) && !GameEngine.areAdjacent(0, 7, size: 6))
        #expect(GameEngine.areAdjacent(35, 29, size: 6))
        // 4×4: 3 and 4 are on different rows.
        #expect(!GameEngine.areAdjacent(3, 4, size: 4))
        #expect(GameEngine.areAdjacent(3, 7, size: 4))
        #expect(!GameEngine.areAdjacent(15, 16, size: 4))
    }

    @Test func swipesUseTheBoardSize() {
        let data = FakeData(["beat"])
        let engine = makeEngine(data, setup: GameSetup(categoryIds: [], difficulty: .easy, grid: .large))
        engine.start(mode: .freeplay)
        engine.tapTile(at: 5)
        #expect(!engine.extendPath(to: 6), "row wrap on 6×6 is not a neighbour")
        #expect(engine.extendPath(to: 11))
    }

    @Test func wordsLongerThanTheBoardAreNeverDealt() {
        let data = FakeData(["abcdefghijklmnopq", "beat"]) // 17 letters: too long for 4×4
        let engine = makeEngine(data, setup: GameSetup(categoryIds: [], difficulty: .easy, grid: .small))
        engine.start(mode: .freeplay)
        #expect(engine.guessWord.word == "beat")
        engine.skipWord()
        #expect(engine.guessWord.word == "beat", "the long word stays out even after the reset")
        #expect(!data.played.contains(1))
    }

    @Test func dealingFollowsTheFilterAndFallsBack() {
        let data = FakeData(["cat", "dog", "owl", "fig", "pea", "yak"])
        func set(_ id: Int, category: Int, _ complexity: Complexity, pro: Bool = false) {
            let w = data.words[id - 1]
            data.words[id - 1] = GameWord(id: w.id, word: w.word, description: w.description, isPro: pro,
                                          categoryId: category, complexity: complexity)
        }
        set(1, category: 24, .medium)            // cat
        set(2, category: 24, .easy)              // dog
        set(3, category: 24, .medium, pro: true) // owl (Premium word)
        set(4, category: 5, .medium)             // fig
        set(5, category: 5, .easy)               // pea
        set(6, category: 24, .hard)              // yak
        let engine = makeEngine(data, setup: GameSetup(categoryIds: [24], difficulty: .medium, grid: .regular), isPro: false)
        engine.start(mode: .freeplay)
        var dealt: [String] = [engine.guessWord.word]
        for _ in 0..<5 {
            engine.skipWord()
            dealt.append(engine.guessWord.word)
        }
        // Medium animals, then other animals, then medium in any category, then anything. Never the Premium word.
        #expect(Array(dealt.prefix(4)) == ["cat", "dog", "yak", "fig"])
        #expect(dealt[4] == "pea")
        #expect(!dealt.contains("owl"))
    }
}
