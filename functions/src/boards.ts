// Leaderboard ids (Phase 6). One board per mode × language × period:
//   {mode}-{lang}-all            e.g. timed5-en-all
//   {mode}-{lang}-week-YYYY-WW   e.g. timed5-uk-week-2026-50 (ISO 8601 week, UTC)
//   daily-{n}-{lang}             Daily Challenge day n (Phase 7) in one word language (each language has its own five
//                                words); n = 1 on 2026-12-01 (UTC here; the app uses the player's local date).
//                                Order: score desc, then timeMs asc.
// The app builds the same ids (WordFinder/Services/Leaderboard/LeaderboardModels.swift); keep both in step.

export const MODES = ["timed2", "timed5", "timed10", "survival"] as const;
export type Mode = (typeof MODES)[number];

export const LANGUAGES = ["en", "uk"] as const;
export type Lang = (typeof LANGUAGES)[number];

/** Modes that are live in the app. Survival is still "Soon": its boards exist in the scheme only. */
export const LIVE_MODES: readonly Mode[] = ["timed2", "timed5", "timed10"];

/** Game length in seconds for timed modes; `null` for survival (no fixed length). */
export function modeSeconds(mode: Mode): number | null {
  switch (mode) {
    case "timed2":
      return 120;
    case "timed5":
      return 300;
    case "timed10":
      return 600;
    case "survival":
      return null;
  }
}

export function isMode(value: unknown): value is Mode {
  return typeof value === "string" && (MODES as readonly string[]).includes(value);
}

export function isLang(value: unknown): value is Lang {
  return typeof value === "string" && (LANGUAGES as readonly string[]).includes(value);
}

/** ISO 8601 week of `date` in UTC: the year that owns the week (can differ from the calendar year) and 1–53. */
export function isoWeek(date: Date): { year: number; week: number } {
  const day = new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate()));
  const weekday = day.getUTCDay() || 7; // Monday = 1 … Sunday = 7
  day.setUTCDate(day.getUTCDate() + 4 - weekday); // Thursday of this week decides the year
  const yearStart = Date.UTC(day.getUTCFullYear(), 0, 1);
  const week = Math.ceil(((day.getTime() - yearStart) / 86_400_000 + 1) / 7);
  return { year: day.getUTCFullYear(), week };
}

/** Monday 00:00 UTC of the ISO week that contains `date`. */
export function weekStart(date: Date): Date {
  const day = new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate()));
  const weekday = day.getUTCDay() || 7;
  day.setUTCDate(day.getUTCDate() - (weekday - 1));
  return day;
}

export function weekPeriod(date: Date): string {
  const { year, week } = isoWeek(date);
  return `week-${year}-${String(week).padStart(2, "0")}`;
}

export function boardId(mode: Mode, lang: Lang, period: "all" | string): string {
  return `${mode}-${lang}-${period}`;
}

/** The boards one game counts for: all time and the current week. */
export function boardsForGame(mode: Mode, lang: Lang, now: Date): string[] {
  return [boardId(mode, lang, "all"), boardId(mode, lang, weekPeriod(now))];
}

export type ParsedBoard =
  | { kind: "mode"; mode: Mode; lang: Lang; period: "all" }
  | { kind: "mode"; mode: Mode; lang: Lang; period: "week"; year: number; week: number }
  | { kind: "daily"; number: number; lang: Lang };

const BOARD_PATTERN = /^(timed2|timed5|timed10|survival)-(en|uk)-(all|week-(\d{4})-(\d{2}))$/;
const DAILY_PATTERN = /^daily-([1-9]\d{0,5})-(en|uk)$/;

export function parseBoardId(id: string): ParsedBoard | null {
  const daily = DAILY_PATTERN.exec(id);
  if (daily) return { kind: "daily", number: Number(daily[1]), lang: daily[2] as Lang };
  const match = BOARD_PATTERN.exec(id);
  if (!match) return null;
  const mode = match[1] as Mode;
  const lang = match[2] as Lang;
  if (match[3] === "all") return { kind: "mode", mode, lang, period: "all" };
  const week = Number(match[5]);
  if (week < 1 || week > 53) return null;
  return { kind: "mode", mode, lang, period: "week", year: Number(match[4]), week };
}

/** Day 1 of the Daily Challenge (phase 7 contract). */
export const DAILY_EPOCH_MS = Date.UTC(2026, 11, 1);

/** Day number of the UTC calendar date of `date`: 1 on 2026-12-01, 0 or less before it. */
export function dailyNumber(date: Date): number {
  const day = Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate());
  return Math.round((day - DAILY_EPOCH_MS) / 86_400_000) + 1;
}

/** UTC midnight that starts day `n`. */
export function dailyStart(n: number): Date {
  return new Date(DAILY_EPOCH_MS + (n - 1) * 86_400_000);
}

/** The daily board of day `n` in word language `lang`: players are ranked only against the same five words. */
export function dailyBoardId(n: number, lang: Lang): string {
  return `daily-${n}-${lang}`;
}
