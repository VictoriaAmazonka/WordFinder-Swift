// Seeded starting results (Phase 6), so the first players are not alone on a board.
// Pure planning here (unit-tested); writing happens in leaderboard.ts (refreshSeeds) and in
// Tools/seed-leaderboard/seed_leaderboard.py, which follows the same rules and the same seed-config.json.
//
// - Scores: log-normal per mode (median, sigma), truncated at the 90th percentile, at least 1 word.
// - Seeds are `isSeed: true`, ids `seed_NNN` (real uids never start with "seed_").
// - Nicknames are generated handles: Adjective+Noun+number or a common first name + number.
// - `updatedAt` is spread over the past weeks (all time) or the days of the week so far (weekly boards).
// - Daily boards (Phase 7, daily-{n}-{lang}, one per word language): `dailyCount` seeds per board, solved words drawn
//   from `daily.solved` (mostly 5), times log-normal around `daily.medianSeconds`, kept within [minSeconds, maxSeconds]
//   so a quick real player always beats every seed; nicknames of the board's language; `updatedAt` within the
//   board's UTC day.
// - Once a board has `hideSeedsAtRealEntries` real entries, seeds are hidden (board doc `seedsHidden`)
//   and no more are generated for it.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { dailyStart, Lang, Mode, modeSeconds, weekStart } from "./boards";
import type { Handles } from "./nickname";

export interface ModeConfig {
  median: number;
  sigma: number;
}

export interface DailySeedConfig {
  /** [solved words, share], shares summing to 1; drawn in this order. */
  solved: [number, number][];
  medianSeconds: number;
  sigma: number;
  /** No seed is faster than this (seeds stay beatable) or slower than maxSeconds. */
  minSeconds: number;
  maxSeconds: number;
}

export interface SeedConfig {
  modes: Partial<Record<Mode, ModeConfig>>;
  daily: DailySeedConfig;
  capPercentile: number;
  allTimeCount: number;
  weeklyCount: number;
  dailyCount: number;
  allTimeSpreadDays: number;
  hideSeedsAtRealEntries: number;
  languages: Lang[];
}

export function loadSeedConfig(): SeedConfig {
  return JSON.parse(readFileSync(join(__dirname, "..", "..", "seed-config.json"), "utf8")) as SeedConfig;
}

/** mulberry32: small seedable RNG in [0, 1). */
export function makeRng(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** Standard normal (Box–Muller). */
export function normal(rng: () => number): number {
  const u = Math.max(rng(), Number.EPSILON);
  const v = rng();
  return Math.sqrt(-2 * Math.log(u)) * Math.cos(2 * Math.PI * v);
}

/** z for the 90th percentile; other percentiles are not used. */
const Z_90 = 1.2815515655446004;

export function scoreCap(config: ModeConfig, capPercentile = 0.9): number {
  if (Math.abs(capPercentile - 0.9) > 1e-9) throw new Error("only the 90th percentile cap is supported");
  return Math.floor(config.median * Math.exp(Z_90 * config.sigma));
}

/** One log-normal score, resampled while it is above the cap (so no pile-up at the cap). */
export function seedScore(config: ModeConfig, rng: () => number, capPercentile = 0.9): number {
  const cap = scoreCap(config, capPercentile);
  for (let i = 0; i < 100; i++) {
    const score = Math.round(config.median * Math.exp(config.sigma * normal(rng)));
    if (score <= cap) return Math.max(1, score);
  }
  return Math.max(1, Math.round(config.median));
}

function pick<T>(list: T[], rng: () => number): T {
  return list[Math.floor(rng() * list.length)];
}

/** A generated handle; Ukrainian boards get mostly Ukrainian first names. Never a real public figure. */
export function seedNickname(lang: Lang, handles: Handles, rng: () => number): string {
  const roll = rng();
  const number = 1 + Math.floor(rng() * 99);
  if (lang === "uk" && roll < 0.55) return `${pick(handles.namesUk, rng)}${number}`;
  if (roll < 0.75) return `${pick(handles.adjectives, rng)}${pick(handles.nouns, rng)}${number}`;
  return `${pick(lang === "uk" ? handles.namesUk : handles.namesEn, rng)}${number}`;
}

export interface SeedEntry {
  id: string;
  nickname: string;
  score: number;
  timeMs: number;
  updatedAt: Date;
  isSeed: true;
}

export interface PlanInput {
  mode: Mode;
  lang: Lang;
  /** How many seeds to add. */
  count: number;
  /** First index for ids (`seed_NNN`), so top-ups never overwrite. */
  startIndex: number;
  /** `updatedAt` is spread uniformly over [from, to]. */
  from: Date;
  to: Date;
  rng: () => number;
}

export function planSeeds(input: PlanInput, config: SeedConfig, handles: Handles): SeedEntry[] {
  const modeConfig = config.modes[input.mode];
  const seconds = modeSeconds(input.mode);
  if (!modeConfig || seconds === null) return [];
  const span = Math.max(0, input.to.getTime() - input.from.getTime());
  const entries: SeedEntry[] = [];
  for (let i = 0; i < input.count; i++) {
    entries.push({
      id: `seed_${String(input.startIndex + i).padStart(3, "0")}`,
      nickname: seedNickname(input.lang, handles, input.rng),
      score: seedScore(modeConfig, input.rng, config.capPercentile),
      timeMs: seconds * 1000,
      updatedAt: new Date(input.from.getTime() + Math.floor(input.rng() * span)),
      isSeed: true,
    });
  }
  return entries;
}

/** Seeds a weekly board should have by `now`: they arrive over the week, like real players. */
export function weeklyTarget(config: SeedConfig, now: Date): number {
  const days = Math.floor((now.getTime() - weekStart(now).getTime()) / 86_400_000) + 1;
  return Math.min(config.weeklyCount, Math.ceil((config.weeklyCount * days) / 7));
}

/** Whether a board should still show (and get) seeds. */
export function seedsVisible(realCount: number, config: SeedConfig): boolean {
  return realCount < config.hideSeedsAtRealEntries;
}

/** Solved words for a daily seed: a draw from `daily.solved`. */
export function dailySolved(config: DailySeedConfig, rng: () => number): number {
  const roll = rng();
  let sum = 0;
  for (const [score, share] of config.solved) {
    sum += share;
    if (roll < sum) return score;
  }
  return config.solved[config.solved.length - 1][0];
}

/** A daily time in ms: log-normal around the median, resampled outside [minSeconds, maxSeconds]. */
export function dailyTimeMs(config: DailySeedConfig, rng: () => number): number {
  for (let i = 0; i < 100; i++) {
    const seconds = config.medianSeconds * Math.exp(config.sigma * normal(rng));
    if (seconds >= config.minSeconds && seconds <= config.maxSeconds) return Math.round(seconds * 1000);
  }
  return Math.round(config.medianSeconds * 1000);
}

export interface DailyPlanInput {
  /** Day number and word language (board daily-{n}-{lang}). */
  number: number;
  lang: Lang;
  count: number;
  startIndex: number;
  rng: () => number;
}

/** Seeds for the daily board of day `number` in `lang`. Draw order (kept by seed_leaderboard.py): nickname,
 *  solved words, time, updatedAt. */
export function planDailySeeds(input: DailyPlanInput, config: SeedConfig, handles: Handles): SeedEntry[] {
  const start = dailyStart(input.number).getTime();
  const entries: SeedEntry[] = [];
  for (let i = 0; i < input.count; i++) {
    const nickname = seedNickname(input.lang, handles, input.rng);
    const score = dailySolved(config.daily, input.rng);
    const timeMs = dailyTimeMs(config.daily, input.rng);
    entries.push({
      id: `seed_${String(input.startIndex + i).padStart(3, "0")}`,
      nickname, score, timeMs,
      updatedAt: new Date(start + Math.floor(input.rng() * 86_400_000)),
      isSeed: true,
    });
  }
  return entries;
}
