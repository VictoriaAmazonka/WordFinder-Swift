import assert from "node:assert/strict";
import { test } from "node:test";
import { formatProblem, Handles, loadJSON, ProfanityFilter } from "../../src/nickname";
import { dailySolved, dailyTimeMs, loadSeedConfig, makeRng, planDailySeeds, planSeeds, scoreCap, seedScore, seedsVisible, weeklyTarget } from "../../src/seeds";

const config = loadSeedConfig();
const handles = loadJSON<Handles>("handles.json");

test("scores follow the configured medians and never pass the 90th-percentile cap", () => {
  for (const [mode, median] of [["timed2", 4], ["timed5", 8], ["timed10", 15]] as const) {
    const modeConfig = config.modes[mode]!;
    assert.equal(modeConfig.median, median);
    const rng = makeRng(42);
    const scores = Array.from({ length: 4000 }, () => seedScore(modeConfig, rng)).sort((a, b) => a - b);
    const cap = scoreCap(modeConfig);
    assert.ok(scores.every((s) => s >= 1 && s <= cap), `${mode} in 1…${cap}`);
    const sampleMedian = scores[scores.length / 2];
    assert.ok(Math.abs(sampleMedian - median) <= 1, `${mode} median ${sampleMedian}`);
  }
  assert.equal(scoreCap(config.modes.timed2!), 7);
  assert.equal(scoreCap(config.modes.timed5!), 14);
  assert.equal(scoreCap(config.modes.timed10!), 26);
});

test("a plan is deterministic for a seed, uses fresh ids and spreads updatedAt", () => {
  const from = new Date("2026-11-01T00:00:00Z");
  const to = new Date("2026-12-13T00:00:00Z");
  const plan = (seed: number) => planSeeds({ mode: "timed5", lang: "uk", count: 150, startIndex: 10, from, to, rng: makeRng(seed) },
    config, handles);
  const a = plan(7);
  assert.deepEqual(a, plan(7));
  assert.notDeepEqual(a, plan(8));
  assert.equal(a[0].id, "seed_010");
  assert.equal(a.at(-1)!.id, "seed_159");
  assert.ok(a.every((e) => e.isSeed && e.timeMs === 300_000));
  assert.ok(a.every((e) => e.updatedAt >= from && e.updatedAt <= to));
  const days = new Set(a.map((e) => e.updatedAt.toISOString().slice(0, 10)));
  assert.ok(days.size > 25, "spread over many days");
});

test("seed nicknames are valid, clean handles; Ukrainian boards get Ukrainian names too", () => {
  const filter = ProfanityFilter.load();
  for (const lang of ["en", "uk"] as const) {
    const seeds = planSeeds({ mode: "timed2", lang, count: 300, startIndex: 0, from: new Date(0), to: new Date(1),
      rng: makeRng(lang === "en" ? 1 : 2) }, config, handles);
    for (const s of seeds) {
      assert.equal(formatProblem(s.nickname), null, s.nickname);
      assert.ok(!filter.isProfane(s.nickname), s.nickname);
    }
    const cyrillic = seeds.filter((s) => /[Ѐ-ӿ]/.test(s.nickname)).length;
    if (lang === "uk") assert.ok(cyrillic > 100); else assert.equal(cyrillic, 0);
  }
});

test("weekly boards fill up over the week; seeds hide at 100 real entries", () => {
  assert.equal(weeklyTarget(config, new Date("2026-12-07T00:10:00Z")), 6);
  assert.equal(weeklyTarget(config, new Date("2026-12-10T12:00:00Z")), 23);
  assert.equal(weeklyTarget(config, new Date("2026-12-13T23:00:00Z")), 40);
  assert.ok(seedsVisible(99, config));
  assert.ok(!seedsVisible(100, config));
});

test("daily seeds: mostly 5 words, times around the median, never faster than the floor", () => {
  const d = config.daily;
  assert.equal(config.dailyCount, 25);
  const rng = makeRng(42);
  const solved = Array.from({ length: 4000 }, () => dailySolved(d, rng));
  const share = (n: number) => solved.filter((s) => s === n).length / solved.length;
  assert.ok(share(5) > 0.65 && share(4) > 0.15 && share(3) > 0.07, `${share(5)} ${share(4)} ${share(3)}`);
  assert.ok(solved.every((s) => s >= 3 && s <= 5));
  const times = Array.from({ length: 4000 }, () => dailyTimeMs(d, rng)).sort((a, b) => a - b);
  assert.ok(times[0] >= d.minSeconds * 1000 && times.at(-1)! <= d.maxSeconds * 1000);
  assert.ok(Math.abs(times[2000] - d.medianSeconds * 1000) < 10_000, `median ${times[2000]}`);
});

test("a daily plan is deterministic, uses both languages and stays within the board's UTC day", () => {
  const plan = (seed: number) => planDailySeeds({ number: 13, count: 25, startIndex: 0, rng: makeRng(seed) }, config, handles);
  const a = plan(7);
  assert.deepEqual(a, plan(7));
  assert.equal(a.length, 25);
  assert.equal(a[0].id, "seed_000");
  assert.equal(a.at(-1)!.id, "seed_024");
  assert.ok(a.every((e) => e.isSeed && e.updatedAt >= new Date("2026-12-13T00:00:00Z") && e.updatedAt < new Date("2026-12-14T00:00:00Z")));
  assert.ok(a.some((e) => /[Ѐ-ӿ]/.test(e.nickname)) && a.some((e) => /^[A-Za-z0-9]+$/.test(e.nickname)));
  // Same plan as Tools/seed-leaderboard (test_seed_leaderboard.py checks these values too).
  assert.deepEqual(a.slice(0, 3).map((e) => [e.nickname, e.score, e.timeMs, e.updatedAt.toISOString()]), DAILY_VECTOR);
});

const DAILY_VECTOR: [string, number, number, string][] = [
  ["LunarRaven97", 5, 155369, "2026-12-13T13:16:47.332Z"],
  ["Віра16", 5, 86758, "2026-12-13T07:02:16.569Z"],
  ["Богдан97", 4, 249162, "2026-12-13T03:42:41.244Z"],
];
