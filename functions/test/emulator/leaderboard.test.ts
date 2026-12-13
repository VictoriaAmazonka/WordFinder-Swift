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
    assert.equal(Object.keys(first).length, 12, "3 modes × 2 languages × (all + week)");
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
