// submitScore validation (Phase 6, daily results Phase 7): pure functions, unit-tested in test/unit/validation.test.ts.
// Anti-cheat looks only at the player's own real results; seeds (isSeed) never take part.
import { dailyNumber, isLang, isMode, Lang, LIVE_MODES, Mode, modeSeconds } from "./boards";

export interface Submission {
  mode: Mode;
  lang: Lang;
  score: number;
  /** The game's clock, hint penalties included (ranks ties). */
  timeMs: number;
  /** Time really played, without hint penalties (rate limit only). Missing from older apps. */
  playedMs?: number;
}

/** What the server keeps per player (`playerMeta/{uid}`, server-only) for the rate limit. */
export interface RateState {
  /** Last accepted (or refused as too fast) submission, ms since epoch. */
  lastSubmitAt?: number;
  /** Start of the current one-hour window and how many submissions it saw. */
  windowStart?: number;
  windowCount?: number;
}

export const LIMITS = {
  /** A word takes at least this many seconds (spec: more words than mode seconds / 6 is impossible). */
  secondsPerWord: 6,
  /** The timer may report a little over the mode length (pauses, rounding). */
  timeSlackMs: 5_000,
  /** Two games can't end closer together than this share of the newer game's played time. */
  minGapShare: 0.9,
  /** At most this many submissions per player per hour. */
  perHour: 30,
  /** A new best may be at most 2× the player's previous best on that board plus this many words. */
  jumpAllowance: 8,
} as const;

export type Rejection =
  | { code: "invalid-argument"; reason: string }
  | { code: "failed-precondition"; reason: string }
  | { code: "resource-exhausted"; reason: string };

/**
 * The optional `playedMs`, kept between the fastest possible time for `score` words and `timeMs`, so it can't be
 * used to submit faster than a shorter `timeMs` would allow. `{}` when missing, `null` when malformed.
 */
function parsePlayed(value: unknown, score: number, timeMs: number, msPerWord: number): { playedMs?: number } | null {
  if (value === undefined) return {};
  if (!Number.isInteger(value) || (value as number) < 0) return null;
  return { playedMs: Math.min(timeMs, Math.max(value as number, score * msPerWord)) };
}

export function parseSubmission(data: unknown): Submission | Rejection {
  if (typeof data !== "object" || data === null) return { code: "invalid-argument", reason: "payload" };
  const { mode, lang, score, timeMs } = data as Record<string, unknown>;
  if (!isMode(mode)) return { code: "invalid-argument", reason: "mode" };
  if (!isLang(lang)) return { code: "invalid-argument", reason: "lang" };
  if (!Number.isInteger(score) || (score as number) < 0) return { code: "invalid-argument", reason: "score" };
  if (!Number.isInteger(timeMs) || (timeMs as number) < 0) return { code: "invalid-argument", reason: "timeMs" };
  const played = parsePlayed((data as Record<string, unknown>).playedMs, score as number, timeMs as number, LIMITS.secondsPerWord * 1000);
  if (!played) return { code: "invalid-argument", reason: "playedMs" };
  return { mode, lang, score: score as number, timeMs: timeMs as number, ...played };
}

/** Most words a game of `mode` can hold; `null` for modes that are not live yet. */
export function maxScore(mode: Mode): number | null {
  const seconds = modeSeconds(mode);
  if (seconds === null || !LIVE_MODES.includes(mode)) return null;
  return Math.floor(seconds / LIMITS.secondsPerWord);
}

/** Is the result possible for the mode at all (no history needed)? */
export function checkPlausible(s: Submission): Rejection | null {
  const seconds = modeSeconds(s.mode);
  const max = maxScore(s.mode);
  if (seconds === null || max === null) return { code: "failed-precondition", reason: "mode-not-live" };
  if (s.score === 0) return { code: "invalid-argument", reason: "zero-score" };
  if (s.score > max) return { code: "invalid-argument", reason: "too-many-words" };
  if (s.timeMs > seconds * 1000 + LIMITS.timeSlackMs) return { code: "invalid-argument", reason: "too-long" };
  if (s.timeMs < s.score * LIMITS.secondsPerWord * 1000) return { code: "invalid-argument", reason: "too-fast" };
  return null;
}

/** A sudden jump over the player's own previous best on the all-time board. */
export function checkJump(score: number, previousBest: number | undefined): Rejection | null {
  if (previousBest === undefined || previousBest <= 0) return null;
  if (score > previousBest * 2 + LIMITS.jumpAllowance) return { code: "invalid-argument", reason: "score-jump" };
  return null;
}

/**
 * Rate limit: games can't overlap, so a game can't end sooner after the previous submission than
 * (most of) its own played time (hint penalties don't count: they add clock time, not real time); plus an hourly cap. Returns the rejection or the next state to store.
 */
export function checkRate(s: { timeMs: number; playedMs?: number }, state: RateState, now: number): { rejection: Rejection | null; next: RateState } {
  const inWindow = state.windowStart !== undefined && now - state.windowStart < 3_600_000;
  const windowStart = inWindow ? state.windowStart! : now;
  const windowCount = (inWindow ? state.windowCount ?? 0 : 0) + 1;
  const next: RateState = { lastSubmitAt: now, windowStart, windowCount };
  if (windowCount > LIMITS.perHour) {
    return { rejection: { code: "resource-exhausted", reason: "hourly-limit" }, next };
  }
  if (state.lastSubmitAt !== undefined && now - state.lastSubmitAt < (s.playedMs ?? s.timeMs) * LIMITS.minGapShare) {
    return { rejection: { code: "resource-exhausted", reason: "too-soon" }, next };
  }
  return { rejection: null, next };
}

export interface StoredEntry {
  score: number;
  timeMs: number;
}

/** Best only: a higher score wins; on a tie the shorter time wins; otherwise the stored entry stays. */
export function isBetter(candidate: StoredEntry, existing: StoredEntry | undefined): boolean {
  if (!existing) return true;
  if (candidate.score !== existing.score) return candidate.score > existing.score;
  return candidate.timeMs < existing.timeMs;
}

// ---------------------------------------------------------------- Daily Challenge (Phase 7)

/** `{ mode: "daily", number, lang, score, timeMs, playedMs? }`: one result for day `number` in word language `lang`
 *  (5 words; board daily-{n}-{lang}). */
export interface DailySubmission {
  mode: "daily";
  number: number;
  lang: Lang;
  score: number;
  timeMs: number;
  /** As in `Submission`. */
  playedMs?: number;
}

export const DAILY_LIMITS = {
  words: 5,
  /** A daily word takes at least this long. */
  msPerWord: 3_000,
  /** A daily result can't take longer than an hour. */
  maxTimeMs: 3_600_000,
  /** Local dates run from UTC−12 to UTC+14, and a game may end after midnight: day n is accepted from
   *  UTC day n − 1 through UTC day n + 2, i.e. n in [today − 2, today + 1]. */
  daysBefore: 2,
  daysAfter: 1,
} as const;

export function isDailyPayload(data: unknown): boolean {
  return typeof data === "object" && data !== null && (data as Record<string, unknown>).mode === "daily";
}

export function parseDailySubmission(data: unknown): DailySubmission | Rejection {
  if (!isDailyPayload(data)) return { code: "invalid-argument", reason: "mode" };
  const { number, lang, score, timeMs } = data as Record<string, unknown>;
  if (!Number.isInteger(number) || (number as number) < 1) return { code: "invalid-argument", reason: "number" };
  if (!isLang(lang)) return { code: "invalid-argument", reason: "lang" };
  if (!Number.isInteger(score) || (score as number) < 0) return { code: "invalid-argument", reason: "score" };
  if (!Number.isInteger(timeMs) || (timeMs as number) < 0) return { code: "invalid-argument", reason: "timeMs" };
  const played = parsePlayed((data as Record<string, unknown>).playedMs, score as number, timeMs as number, DAILY_LIMITS.msPerWord);
  if (!played) return { code: "invalid-argument", reason: "playedMs" };
  return { mode: "daily", number: number as number, lang, score: score as number, timeMs: timeMs as number, ...played };
}

/** Is the daily result possible at `now` (day window, 1–5 words, 3 s per word, at most an hour)? */
export function checkDailyPlausible(s: DailySubmission, now: Date): Rejection | null {
  const today = dailyNumber(now);
  if (s.number < today - DAILY_LIMITS.daysBefore || s.number > today + DAILY_LIMITS.daysAfter) {
    return { code: "failed-precondition", reason: "wrong-day" };
  }
  if (s.score === 0) return { code: "invalid-argument", reason: "zero-score" };
  if (s.score > DAILY_LIMITS.words) return { code: "invalid-argument", reason: "too-many-words" };
  if (s.timeMs > DAILY_LIMITS.maxTimeMs) return { code: "invalid-argument", reason: "too-long" };
  if (s.timeMs < s.score * DAILY_LIMITS.msPerWord) return { code: "invalid-argument", reason: "too-fast" };
  return null;
}
