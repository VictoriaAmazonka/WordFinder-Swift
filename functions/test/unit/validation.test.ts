import assert from "node:assert/strict";
import { test } from "node:test";
import {
  checkDailyPlausible, checkJump, checkPlausible, checkRate, DailySubmission, isBetter, isDailyPayload, LIMITS, maxScore,
  parseDailySubmission, parseSubmission, Submission,
} from "../../src/validation";

const game = (over: Partial<Submission> = {}): Submission => ({ mode: "timed5", lang: "en", score: 12, timeMs: 300_000, ...over });

test("payloads with a wrong type or value are refused", () => {
  assert.deepEqual(parseSubmission(game()), game());
  for (const bad of [null, 5, {}, { ...game(), mode: "timed3" }, { ...game(), lang: "de" }, { ...game(), score: 1.5 },
    { ...game(), score: -1 }, { ...game(), score: "12" }, { ...game(), timeMs: -5 }, { ...game(), timeMs: undefined }]) {
    assert.ok("code" in (parseSubmission(bad) as object), JSON.stringify(bad));
  }
});

test("more words than mode seconds / 6 is impossible", () => {
  assert.equal(maxScore("timed2"), 20);
  assert.equal(maxScore("timed5"), 50);
  assert.equal(maxScore("timed10"), 100);
  assert.equal(checkPlausible(game({ score: 50 })), null);
  assert.equal(checkPlausible(game({ score: 51 }))?.reason, "too-many-words");
  assert.equal(checkPlausible(game({ mode: "timed2", score: 21, timeMs: 120_000 }))?.reason, "too-many-words");
});

test("time must fit the mode and the words", () => {
  assert.equal(checkPlausible(game({ timeMs: 305_000 })), null);
  assert.equal(checkPlausible(game({ timeMs: 305_001 }))?.reason, "too-long");
  assert.equal(checkPlausible(game({ score: 10, timeMs: 59_999 }))?.reason, "too-fast");
  assert.equal(checkPlausible(game({ score: 10, timeMs: 60_000 })), null, "a player may end a game early");
  assert.equal(checkPlausible(game({ score: 0 }))?.reason, "zero-score");
});

test("survival is not live yet", () => {
  assert.equal(maxScore("survival"), null);
  assert.equal(checkPlausible(game({ mode: "survival" }))?.code, "failed-precondition");
});

test("a sudden jump over the player's own best is refused", () => {
  assert.equal(checkJump(30, undefined), null, "first result: only the mode limit applies");
  assert.equal(checkJump(5 * 2 + LIMITS.jumpAllowance, 5), null);
  assert.equal(checkJump(5 * 2 + LIMITS.jumpAllowance + 1, 5)?.reason, "score-jump");
});

test("games can't overlap: the next result needs most of its played time since the last one", () => {
  const t0 = 1_000_000_000;
  const first = checkRate(game(), {}, t0);
  assert.equal(first.rejection, null);
  assert.equal(checkRate(game(), first.next, t0 + 200_000).rejection?.reason, "too-soon");
  assert.equal(checkRate(game(), first.next, t0 + 270_000).rejection, null);
  assert.equal(checkRate(game({ timeMs: 30_000, score: 2 }), first.next, t0 + 30_000).rejection, null,
    "a short game right after another is fine");
});

test("at most 30 results an hour; the window resets after an hour", () => {
  let state = {};
  let now = 0;
  for (let i = 0; i < LIMITS.perHour; i++) {
    const r = checkRate(game({ timeMs: 60_000, score: 1 }), state, now);
    assert.equal(r.rejection, null, `submission ${i + 1}`);
    state = r.next;
    now += 60_000;
  }
  assert.equal(checkRate(game({ timeMs: 60_000, score: 1 }), state, now - 1).rejection?.reason, "hourly-limit");
  assert.equal(checkRate(game({ timeMs: 60_000, score: 1 }), state, 3_600_000).rejection, null);
});

test("only the best result is kept", () => {
  assert.ok(isBetter({ score: 5, timeMs: 300_000 }, undefined));
  assert.ok(isBetter({ score: 6, timeMs: 300_000 }, { score: 5, timeMs: 100_000 }));
  assert.ok(!isBetter({ score: 4, timeMs: 1_000 }, { score: 5, timeMs: 300_000 }));
  assert.ok(isBetter({ score: 5, timeMs: 299_000 }, { score: 5, timeMs: 300_000 }), "tie: faster wins");
  assert.ok(!isBetter({ score: 5, timeMs: 300_000 }, { score: 5, timeMs: 300_000 }));
});

const NOW = new Date("2026-12-13T10:00:00Z"); // UTC day 13
const daily = (over: Partial<DailySubmission> = {}): DailySubmission =>
  ({ mode: "daily", number: 13, lang: "uk", score: 5, timeMs: 140_000, ...over });

test("daily payloads parse; bad ones are refused", () => {
  assert.ok(isDailyPayload(daily()));
  assert.ok(!isDailyPayload(game()));
  assert.deepEqual(parseDailySubmission(daily()), daily());
  for (const bad of [{ ...daily(), number: 0 }, { ...daily(), number: "13" }, { ...daily(), number: 1.5 },
    { ...daily(), lang: "de" }, { ...daily(), score: -1 }, { ...daily(), score: 2.5 }, { ...daily(), timeMs: -1 }, game()]) {
    assert.ok("code" in (parseDailySubmission(bad) as object), JSON.stringify(bad));
  }
  assert.ok("code" in (parseSubmission(daily()) as object), "the mode parser never takes a daily payload");
});

test("a daily result is for a day near today (UTC −2 … +1)", () => {
  for (const n of [11, 12, 13, 14]) assert.equal(checkDailyPlausible(daily({ number: n }), NOW), null, `day ${n}`);
  for (const n of [1, 10, 15, 400]) assert.equal(checkDailyPlausible(daily({ number: n }), NOW)?.reason, "wrong-day", `day ${n}`);
});

test("a daily result has 1–5 words, ≥ 3 s per word and at most an hour", () => {
  assert.equal(checkDailyPlausible(daily({ score: 0 }), NOW)?.reason, "zero-score");
  assert.equal(checkDailyPlausible(daily({ score: 6 }), NOW)?.reason, "too-many-words");
  assert.equal(checkDailyPlausible(daily({ score: 5, timeMs: 14_999 }), NOW)?.reason, "too-fast");
  assert.equal(checkDailyPlausible(daily({ score: 5, timeMs: 15_000 }), NOW), null);
  assert.equal(checkDailyPlausible(daily({ score: 1, timeMs: 3_000 }), NOW), null);
  assert.equal(checkDailyPlausible(daily({ timeMs: 3_600_000 }), NOW), null);
  assert.equal(checkDailyPlausible(daily({ timeMs: 3_600_001 }), NOW)?.reason, "too-long");
});

test("daily results share the rate limit with timed games", () => {
  const first = checkRate(game({ mode: "timed2", score: 5, timeMs: 120_000 }), {}, 0);
  assert.equal(checkRate(daily({ timeMs: 140_000 }), first.next, 100_000).rejection?.reason, "too-soon");
  assert.equal(checkRate(daily({ timeMs: 100_000 }), first.next, 100_000).rejection, null);
});

test("hint penalties don't count for the rate limit", () => {
  const state = { lastSubmitAt: 0, windowStart: 0, windowCount: 1 };
  // A 2-minute clock with 40 s of hint penalties takes 80 s to play.
  const hinted = parseSubmission(game({ mode: "timed2", score: 5, timeMs: 120_000, playedMs: 80_000 })) as Submission;
  assert.equal(checkRate(hinted, state, 80_000).rejection, null);
  assert.equal(checkRate(hinted, state, 60_000).rejection?.reason, "too-soon");
  const hintedDaily = parseDailySubmission(daily({ timeMs: 115_000, playedMs: 90_000 })) as DailySubmission;
  assert.equal(checkRate(hintedDaily, state, 90_000).rejection, null);
  assert.equal(hintedDaily.timeMs, 115_000, "the board still ranks by the clock with penalties");
});

test("playedMs is optional and can't go below the fastest possible time or above the clock", () => {
  assert.equal((parseSubmission(game()) as Submission).playedMs, undefined, "older apps");
  assert.equal((parseSubmission(game({ score: 12, playedMs: 0 })) as Submission).playedMs, 72_000);
  assert.equal((parseSubmission(game({ playedMs: 999_000 })) as Submission).playedMs, 300_000);
  assert.equal((parseDailySubmission(daily({ playedMs: 0 })) as DailySubmission).playedMs, 15_000);
  for (const playedMs of [-1, 1.5, "80000", null]) {
    assert.ok("code" in (parseSubmission({ ...game(), playedMs }) as object), String(playedMs));
    assert.ok("code" in (parseDailySubmission({ ...daily(), playedMs }) as object), String(playedMs));
  }
});
