import assert from "node:assert/strict";
import { test } from "node:test";
import { checkJump, checkPlausible, checkRate, isBetter, LIMITS, maxScore, parseSubmission, Submission } from "../../src/validation";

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
