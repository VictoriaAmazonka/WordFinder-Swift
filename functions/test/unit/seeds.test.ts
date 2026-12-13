import assert from "node:assert/strict";
import { test } from "node:test";
import { formatProblem, Handles, loadJSON, ProfanityFilter } from "../../src/nickname";
import { loadSeedConfig, makeRng, planSeeds, scoreCap, seedScore, seedsVisible, weeklyTarget } from "../../src/seeds";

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
