// Emulator tests for src/leaderboard.ts (Firestore side of submitScore, deletePlayerData, nickname copy, seeds).
// From the repo root:
//   firebase emulators:exec --only firestore --project demo-wordfinder "cd functions && $(command -v npm) run test:emulator"
import assert from "node:assert/strict";
import { after, beforeEach, describe, test } from "node:test";
import { deleteApp, initializeApp } from "firebase-admin/app";
import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { Context, deletePlayerData, propagateNickname, refreshSeeds, submitScore } from "../../src/leaderboard";
import { defaultNickname, Handles, loadJSON, ProfanityFilter } from "../../src/nickname";
import { loadSeedConfig } from "../../src/seeds";

const PROJECT = "demo-wordfinder";
const host = process.env.FIRESTORE_EMULATOR_HOST;
if (!host) throw new Error("Run under the Firestore emulator (FIRESTORE_EMULATOR_HOST is not set)");

const app = initializeApp({ projectId: PROJECT }, "emulator-tests");
const db = getFirestore(app);
const handles = loadJSON<Handles>("handles.json");
const ctx: Context = { db, filter: ProfanityFilter.load(), handles, config: loadSeedConfig() };

const NOW = new Date("2026-12-13T10:00:00Z"); // ISO week 2026-50
const later = (minutes: number) => new Date(NOW.getTime() + minutes * 60_000);
const ALL = "timed5-en-all";
const WEEK = "timed5-en-week-2026-50";
const game = (score: number, timeMs = 300_000) => ({ mode: "timed5", lang: "en", score, timeMs });
const entry = (board: string, uid: string) => db.doc(`leaderboards/${board}/entries/${uid}`).get();

beforeEach(async () => {
  await fetch(`http://${host}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: "DELETE" });
});

after(async () => {
  await deleteApp(app);
});

describe("submitScore", () => {
  test("a first result lands on the all-time and this week's board", async () => {
    await db.doc("players/u1").set({ nickname: "Quiet Owl" });
    const result = await submitScore(ctx, "u1", game(12), NOW);
    assert.ok(result.ok);
    assert.deepEqual(result.standings.map((s) => [s.boardId, s.period, s.score, s.improved, s.rank, s.total]),
      [[ALL, "all", 12, true, 1, 1], [WEEK, "week", 12, true, 1, 1]]);
    const stored = (await entry(ALL, "u1")).data()!;
    assert.equal(stored.nickname, "Quiet Owl");
    assert.equal(stored.isSeed, false);
    assert.equal(stored.score, 12);
    assert.equal((await db.doc(`leaderboards/${ALL}`).get()).data()!.realCount, 1);
    assert.deepEqual((await db.doc("playerMeta/u1").get()).data()!.boards, [ALL, WEEK]);
  });

  test("only the best result is kept and counted once", async () => {
    assert.ok((await submitScore(ctx, "u1", game(12), NOW)).ok);
    const worse = await submitScore(ctx, "u1", game(9), later(6));
    assert.ok(worse.ok);
    assert.deepEqual(worse.standings.map((s) => [s.score, s.improved]), [[12, false], [12, false]]);
    const better = await submitScore(ctx, "u1", game(14), later(12));
    assert.ok(better.ok);
    assert.equal((await entry(ALL, "u1")).data()!.score, 14);
    assert.equal((await db.doc(`leaderboards/${ALL}`).get()).data()!.realCount, 1);
  });

  test("impossible results are refused and write nothing", async () => {
    for (const bad of [game(51), game(10, 30_000), game(5, 400_000), { ...game(5), mode: "survival" }, { ...game(5), lang: "de" }]) {
      const result = await submitScore(ctx, "u1", bad, NOW);
      assert.ok(!result.ok, JSON.stringify(bad));
    }
    assert.equal((await entry(ALL, "u1")).exists, false);
    assert.equal((await db.doc("playerMeta/u1").get()).exists, false);
  });

  test("rate limit: a second 5-minute game can't end a minute after the first", async () => {
    assert.ok((await submitScore(ctx, "u1", game(10), NOW)).ok);
    const tooSoon = await submitScore(ctx, "u1", game(11), later(1));
    assert.ok(!tooSoon.ok && tooSoon.rejection.reason === "too-soon");
    assert.equal((await entry(ALL, "u1")).data()!.score, 10);
  });

  test("a sudden jump over the player's own best is refused; seeds never count", async () => {
    await refreshSeeds(ctx, NOW);
    assert.ok((await submitScore(ctx, "u1", game(4), NOW)).ok);
    const jump = await submitScore(ctx, "u1", game(4 * 2 + 9), later(6));
    assert.ok(!jump.ok && jump.rejection.reason === "score-jump");
    assert.ok((await submitScore(ctx, "u1", game(16), later(12))).ok);
  });

  test("ranks count seeds until the board has 100 real players, then hide them", async () => {
    await refreshSeeds(ctx, NOW);
    const seeds = (await db.collection(`leaderboards/${ALL}/entries`).get()).size;
    assert.equal(seeds, 150);
    const first = await submitScore(ctx, "u1", game(3), NOW);
    assert.ok(first.ok);
    assert.equal(first.standings[0].total, 151);
    assert.ok(first.standings[0].rank > 1);

    await db.doc(`leaderboards/${ALL}`).set({ realCount: 99 }, { merge: true });
    const hundredth = await submitScore(ctx, "u2", game(3), NOW);
    assert.ok(hundredth.ok);
    const board = (await db.doc(`leaderboards/${ALL}`).get()).data()!;
    assert.equal(board.realCount, 100);
    assert.equal(board.seedsHidden, true);
    assert.deepEqual([hundredth.standings[0].rank, hundredth.standings[0].total], [1, 2], "seeds no longer counted");
    assert.deepEqual(await refreshSeeds(ctx, later(60 * 24)).then((a) => a[ALL]), 0, "no new seeds");
  });

  test("bad or missing nicknames are replaced by the player's default handle", async () => {
    await db.doc("players/u1").set({ nickname: "fuckface" });
    assert.ok((await submitScore(ctx, "u1", game(5), NOW)).ok);
    assert.equal((await entry(ALL, "u1")).data()!.nickname, defaultNickname("u1", handles));
    assert.ok((await submitScore(ctx, "u2", game(5), NOW)).ok);
    assert.equal((await entry(ALL, "u2")).data()!.nickname, defaultNickname("u2", handles));
  });
});

describe("nickname changes", () => {
  test("reach every board the player is on, filtered", async () => {
    assert.ok((await submitScore(ctx, "u1", game(5), NOW)).ok);
    assert.equal(await propagateNickname(ctx, "u1", "Тарас_42"), 2);
    assert.equal((await entry(WEEK, "u1")).data()!.nickname, "Тарас_42");
    await propagateNickname(ctx, "u1", "Хуйло");
    assert.equal((await entry(ALL, "u1")).data()!.nickname, defaultNickname("u1", handles));
  });
});

describe("deletePlayerData", () => {
  test("removes the player, the server state and every entry; seeds and others stay", async () => {
    await refreshSeeds(ctx, NOW);
    await db.doc("players/u1").set({ nickname: "Quiet Owl" });
    assert.ok((await submitScore(ctx, "u1", game(5), NOW)).ok);
    assert.ok((await submitScore(ctx, "u1", { ...game(3, 120_000), mode: "timed2" }, later(6))).ok);
    assert.ok((await submitScore(ctx, "u2", game(6), NOW)).ok);

    assert.deepEqual(await deletePlayerData(ctx, "u1"), { deletedEntries: 4 });
    for (const board of [ALL, WEEK, "timed2-en-all", "timed2-en-week-2026-50"]) {
      assert.equal((await entry(board, "u1")).exists, false, board);
    }
    assert.equal((await db.doc("players/u1").get()).exists, false);
    assert.equal((await db.doc("playerMeta/u1").get()).exists, false);
    assert.equal((await entry(ALL, "u2")).exists, true);
    assert.equal((await db.collection(`leaderboards/${ALL}/entries`).where("isSeed", "==", true).get()).size, 150);
    assert.equal((await db.doc(`leaderboards/${ALL}`).get()).data()!.realCount, 1);
    assert.deepEqual(await deletePlayerData(ctx, "u1"), { deletedEntries: 0 }, "twice is fine");
  });
});

describe("refreshSeeds", () => {
  test("seeds every live board once, and weekly boards grow over the week", async () => {
    const monday = new Date("2026-12-07T00:10:00Z");
    const first = await refreshSeeds(ctx, monday);
    assert.equal(first["timed2-uk-all"], 150);
    assert.equal(first["timed10-en-week-2026-50"], 6);
    assert.equal(Object.keys(first).length, 16, "3 modes × 2 languages × (all + week), daily today + tomorrow × 2 languages");
    assert.deepEqual([first["daily-7-en"], first["daily-7-uk"], first["daily-8-en"], first["daily-8-uk"]], [25, 25, 25, 25]);
    const again = await refreshSeeds(ctx, monday);
    assert.ok(Object.values(again).every((n) => n === 0), "idempotent");
    const thursday = await refreshSeeds(ctx, new Date("2026-12-10T00:10:00Z"));
    assert.equal(thursday["timed10-en-week-2026-50"], 23 - 6);
    assert.equal(thursday["timed10-en-all"], 0);

    const week = await db.collection("leaderboards/timed10-en-week-2026-50/entries").get();
    assert.equal(week.size, 23);
    for (const doc of week.docs) {
      const seed = doc.data();
      assert.ok(doc.id.startsWith("seed_"));
      assert.equal(seed.isSeed, true);
      assert.ok(seed.score >= 1 && seed.score <= 26);
      const at = (seed.updatedAt as Timestamp).toDate();
      assert.ok(at >= new Date("2026-12-07T00:00:00Z") && at <= new Date("2026-12-10T00:10:00Z"));
    }
  });
});

describe("daily boards", () => {
  const DAY = "daily-13-en"; // NOW is 2026-12-13 (UTC)
  const DAY_UK = "daily-13-uk";
  const daily = (score: number, timeMs: number, over: Record<string, unknown> = {}) =>
    ({ mode: "daily", number: 13, lang: "en", score, timeMs, ...over });

  test("the first result lands on daily-{n}-{lang} with its time; the board doc is kind daily", async () => {
    await db.doc("players/u1").set({ nickname: "Quiet Owl" });
    const result = await submitScore(ctx, "u1", daily(5, 140_000), NOW);
    assert.ok(result.ok);
    assert.deepEqual(result.standings, [{ boardId: DAY, period: "daily", score: 5, timeMs: 140_000, improved: true, rank: 1, total: 1 }]);
    const stored = (await entry(DAY, "u1")).data()!;
    assert.deepEqual([stored.nickname, stored.score, stored.timeMs, stored.isSeed], ["Quiet Owl", 5, 140_000, false]);
    const board = (await db.doc(`leaderboards/${DAY}`).get()).data()!;
    assert.deepEqual([board.kind, board.number, board.lang, board.realCount, board.seedsHidden], ["daily", 13, "en", 1, false]);
    assert.deepEqual((await db.doc("playerMeta/u1").get()).data()!.boards, [DAY]);
    assert.equal((await db.doc(`leaderboards/${DAY_UK}`).get()).exists, false, "the other language's board is untouched");
  });

  test("each language has its own board: players are ranked only against the same words", async () => {
    assert.ok((await submitScore(ctx, "u1", daily(5, 140_000), NOW)).ok);
    assert.ok((await submitScore(ctx, "u2", daily(5, 100_000), NOW)).ok);
    const uk = await submitScore(ctx, "u3", daily(4, 200_000, { lang: "uk" }), NOW);
    assert.ok(uk.ok);
    assert.deepEqual(uk.standings, [{ boardId: DAY_UK, period: "daily", score: 4, timeMs: 200_000, improved: true, rank: 1, total: 1 }]);
    const ukBoard = (await db.doc(`leaderboards/${DAY_UK}`).get()).data()!;
    assert.deepEqual([ukBoard.kind, ukBoard.number, ukBoard.lang, ukBoard.realCount], ["daily", 13, "uk", 1]);
    assert.equal((await db.doc(`leaderboards/${DAY}`).get()).data()!.realCount, 2);
  });

  test("a published day must have words in the result's language; an unpublished day is accepted", async () => {
    await db.doc("daily/13").set({ number: 13, words: { en: [1001, 1002, 1003, 1004, 1005] } });
    const uk = await submitScore(ctx, "u1", daily(5, 140_000, { lang: "uk" }), NOW);
    assert.ok(!uk.ok);
    assert.deepEqual(uk.rejection, { code: "failed-precondition", reason: "wrong-language" });
    assert.equal((await db.doc(`leaderboards/${DAY_UK}`).get()).exists, false);
    assert.ok((await submitScore(ctx, "u1", daily(5, 140_000), NOW)).ok, "the day's English words");
    assert.ok((await submitScore(ctx, "u2", daily(5, 140_000, { number: 12, lang: "uk" }), NOW)).ok, "day 12 not published");
  });

  test("one result per player: a later submit returns the stored standing, unchanged and not rate-limited", async () => {
    assert.ok((await submitScore(ctx, "u1", daily(3, 200_000), NOW)).ok);
    const again = await submitScore(ctx, "u1", daily(5, 60_000), later(0.1));
    assert.ok(again.ok, JSON.stringify(again));
    assert.deepEqual(again.standings[0], { boardId: DAY, period: "daily", score: 3, timeMs: 200_000, improved: false, rank: 1, total: 1 });
    assert.equal((await entry(DAY, "u1")).data()!.score, 3);
    assert.equal((await db.doc(`leaderboards/${DAY}`).get()).data()!.realCount, 1);
  });

  test("order: more words first, then the faster time", async () => {
    assert.ok((await submitScore(ctx, "u1", daily(5, 140_000), NOW)).ok);
    assert.ok((await submitScore(ctx, "u2", daily(5, 100_000), NOW)).ok);
    const slow = await submitScore(ctx, "u3", daily(4, 50_000), NOW);
    assert.ok(slow.ok);
    assert.deepEqual([slow.standings[0].rank, slow.standings[0].total], [3, 3]);
    const u1 = await submitScore(ctx, "u1", daily(5, 140_000), later(10));
    assert.ok(u1.ok);
    assert.equal(u1.standings[0].rank, 2);
    const tie = await submitScore(ctx, "u4", daily(5, 100_000), NOW);
    assert.ok(tie.ok);
    assert.equal(tie.standings[0].rank, 1, "the same score and time share a rank");
  });

  test("results for another day, impossible results and timed-game fields are refused and write nothing", async () => {
    for (const bad of [daily(5, 140_000, { number: 10 }), daily(5, 140_000, { number: 15 }), daily(6, 140_000),
      daily(5, 14_000), daily(0, 140_000), daily(5, 3_600_001), daily(5, 140_000, { number: 0 }), daily(5, 140_000, { lang: "de" })]) {
      const result = await submitScore(ctx, "u1", bad, NOW);
      assert.ok(!result.ok, JSON.stringify(bad));
    }
    assert.equal((await db.collection(`leaderboards/${DAY}/entries`).get()).size, 0);
    assert.equal((await db.collection(`leaderboards/${DAY_UK}/entries`).get()).size, 0);
    assert.equal((await db.doc("playerMeta/u1").get()).exists, false);
  });

  test("seeds: 25 on today's and tomorrow's board per language, once; ranks count them until 100 real players", async () => {
    const boards = [DAY, DAY_UK, "daily-14-en", "daily-14-uk"];
    const added = await refreshSeeds(ctx, NOW);
    assert.deepEqual(boards.map((b) => added[b]), [25, 25, 25, 25]);
    assert.deepEqual(await refreshSeeds(ctx, later(60)).then((a) => boards.map((b) => a[b])), [0, 0, 0, 0], "once each");
    const board = (await db.doc(`leaderboards/${DAY}`).get()).data()!;
    assert.deepEqual([board.kind, board.number, board.lang, board.seedCount], ["daily", 13, "en", 25]);
    const ukSeeds = (await db.collection(`leaderboards/${DAY_UK}/entries`).get()).docs.map((d) => d.data().nickname as string);
    assert.ok(ukSeeds.filter((n) => /[Ѐ-ӿ]/.test(n)).length > 12, "Ukrainian board: mostly Ukrainian names");
    const enSeeds = (await db.collection(`leaderboards/${DAY}/entries`).get()).docs.map((d) => d.data().nickname as string);
    assert.ok(enSeeds.every((n) => !/[Ѐ-ӿ]/.test(n)), "English board: no Ukrainian names");
    const seeds = (await db.collection(`leaderboards/${DAY}/entries`).get()).docs.map((d) => d.data());
    const d = ctx.config.daily;
    assert.ok(seeds.every((s) => s.isSeed && s.score >= 1 && s.score <= 5 && s.timeMs >= d.minSeconds * 1000));
    const fast = await submitScore(ctx, "u1", daily(5, d.minSeconds * 1000 - 1), NOW);
    assert.ok(fast.ok);
    assert.deepEqual([fast.standings[0].rank, fast.standings[0].total], [1, 26], "a quick player beats every seed");

    await db.doc(`leaderboards/${DAY}`).set({ realCount: 99 }, { merge: true });
    const hundredth = await submitScore(ctx, "u2", daily(3, 300_000), NOW);
    assert.ok(hundredth.ok);
    assert.equal((await db.doc(`leaderboards/${DAY}`).get()).data()!.seedsHidden, true);
    assert.deepEqual([hundredth.standings[0].rank, hundredth.standings[0].total], [2, 2], "seeds no longer counted");
  });

  test("deletePlayerData removes daily entries too", async () => {
    await refreshSeeds(ctx, NOW);
    assert.ok((await submitScore(ctx, "u1", game(5), NOW)).ok);
    assert.ok((await submitScore(ctx, "u1", daily(4, 120_000), later(6))).ok);
    assert.deepEqual(await deletePlayerData(ctx, "u1"), { deletedEntries: 3 });
    assert.equal((await entry(DAY, "u1")).exists, false);
    assert.equal((await db.doc(`leaderboards/${DAY}`).get()).data()!.realCount, 0);
    assert.equal((await db.collection(`leaderboards/${DAY}/entries`).get()).size, 25, "seeds stay");
    assert.equal((await db.collection(`leaderboards/${DAY_UK}/entries`).get()).size, 25, "other language untouched");
  });
});
