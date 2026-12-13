import assert from "node:assert/strict";
import { test } from "node:test";
import { boardId, boardsForGame, dailyBoardId, dailyNumber, dailyStart, isoWeek, parseBoardId, weekPeriod, weekStart } from "../../src/boards";

test("ISO weeks, including years whose week 1 starts in December or ends in January", () => {
  assert.deepEqual(isoWeek(new Date("2026-12-13T12:00:00Z")), { year: 2026, week: 50 });
  assert.deepEqual(isoWeek(new Date("2026-01-01T00:00:00Z")), { year: 2026, week: 1 });
  assert.deepEqual(isoWeek(new Date("2027-01-01T00:00:00Z")), { year: 2026, week: 53 });
  assert.deepEqual(isoWeek(new Date("2024-12-30T00:00:00Z")), { year: 2025, week: 1 });
  assert.deepEqual(isoWeek(new Date("2021-01-03T23:59:59Z")), { year: 2020, week: 53 });
  assert.equal(weekPeriod(new Date("2026-03-02T00:00:00Z")), "week-2026-10");
});

test("week starts on Monday 00:00 UTC", () => {
  assert.equal(weekStart(new Date("2026-12-13T23:00:00Z")).toISOString(), "2026-12-07T00:00:00.000Z");
  assert.equal(weekStart(new Date("2026-12-07T00:00:00Z")).toISOString(), "2026-12-07T00:00:00.000Z");
});

test("a game counts for the all-time and the current week's board", () => {
  assert.deepEqual(boardsForGame("timed5", "uk", new Date("2026-12-13T10:00:00Z")),
    ["timed5-uk-all", "timed5-uk-week-2026-50"]);
  assert.equal(boardId("timed2", "en", "all"), "timed2-en-all");
});

test("board ids parse back; anything else is refused", () => {
  assert.deepEqual(parseBoardId("timed10-en-all"), { kind: "mode", mode: "timed10", lang: "en", period: "all" });
  assert.deepEqual(parseBoardId("survival-uk-week-2026-07"),
    { kind: "mode", mode: "survival", lang: "uk", period: "week", year: 2026, week: 7 });
  assert.deepEqual(parseBoardId("daily-312-en"), { kind: "daily", number: 312, lang: "en" });
  assert.deepEqual(parseBoardId("daily-312-uk"), { kind: "daily", number: 312, lang: "uk" });
  for (const bad of ["timed3-en-all", "timed5-de-all", "timed5-en-week-2026-54", "timed5-en-week-26-5", "daily-0", "daily-x",
    "daily-312", "daily-0-en", "daily-312-de", "daily-312-en-all", ""]) {
    assert.equal(parseBoardId(bad), null, bad);
  }
});

test("daily day numbers: 1 on 2026-12-01 (UTC), board daily-{n}-{lang}", () => {
  assert.equal(dailyNumber(new Date("2026-12-01T00:00:00Z")), 1);
  assert.equal(dailyNumber(new Date("2026-12-01T23:59:59Z")), 1);
  assert.equal(dailyNumber(new Date("2026-12-13T10:00:00Z")), 13);
  assert.equal(dailyNumber(new Date("2027-01-01T00:00:00Z")), 32);
  assert.equal(dailyNumber(new Date("2027-12-01T00:00:00Z")), 366);
  assert.equal(dailyNumber(new Date("2026-11-30T23:59:59Z")), 0);
  assert.equal(dailyStart(32).toISOString(), "2027-01-01T00:00:00.000Z");
  assert.equal(dailyBoardId(13, "en"), "daily-13-en");
  assert.equal(dailyBoardId(13, "uk"), "daily-13-uk");
  assert.deepEqual(parseBoardId(dailyBoardId(300, "uk")), { kind: "daily", number: 300, lang: "uk" });
});
