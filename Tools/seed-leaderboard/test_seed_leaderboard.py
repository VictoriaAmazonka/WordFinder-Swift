"""Tests for seed_leaderboard.py (stdlib only): python3 -m unittest discover -s Tools/seed-leaderboard -p 'test_*.py'"""
import json
import subprocess
import sys
import unittest
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import seed_leaderboard as sl  # noqa: E402

CONFIG = sl.load_json(sl.CONFIG)
HANDLES = sl.load_json(sl.HANDLES)
PROFANITY = sl.load_json(sl.ROOT / "functions" / "data" / "profanity.json")
NOW = datetime(2026, 12, 13, 10, 0, tzinfo=timezone.utc)


class SeedTests(unittest.TestCase):
    def test_rng_matches_the_typescript_mulberry32(self):
        # First values of makeRng(42) in functions/src/seeds.ts.
        rng = sl.Mulberry32(42)
        self.assertEqual([round(rng(), 10) for _ in range(3)], [0.6011037519, 0.4482905590, 0.8524657935])

    def test_caps_are_the_90th_percentile(self):
        self.assertEqual([sl.score_cap(CONFIG["modes"][m]) for m in ("timed2", "timed5", "timed10")], [7, 14, 26])

    def test_scores_follow_the_median_and_stay_under_the_cap(self):
        for mode, median in (("timed2", 4), ("timed5", 8), ("timed10", 15)):
            rng = sl.Mulberry32(7)
            scores = sorted(sl.seed_score(CONFIG["modes"][mode], rng) for _ in range(4000))
            self.assertLessEqual(abs(scores[2000] - median), 1, mode)
            self.assertTrue(1 <= scores[0] and scores[-1] <= sl.score_cap(CONFIG["modes"][mode]), mode)

    def test_nicknames_are_valid_clean_handles(self):
        bad = [w.lower() for w in PROFANITY["contains"]["en"] + PROFANITY["contains"]["uk"]]
        for lang in ("en", "uk"):
            rng = sl.Mulberry32(3)
            names = [sl.seed_nickname(lang, HANDLES, rng) for _ in range(300)]
            for name in names:
                self.assertTrue(3 <= len(name) <= 16, name)
                self.assertFalse(any(word in name.lower() for word in bad), name)
            cyrillic = sum(any("Ѐ" <= c <= "ӿ" for c in n) for n in names)
            if lang == "uk":
                self.assertGreater(cyrillic, 100)
            else:
                self.assertEqual(cyrillic, 0)

    def test_weeks_and_targets_match_the_functions(self):
        self.assertEqual(sl.iso_week_period(NOW), "week-2026-50")
        self.assertEqual(sl.iso_week_period(datetime(2027, 1, 1, tzinfo=timezone.utc)), "week-2026-53")
        self.assertEqual(sl.weekly_target(CONFIG, datetime(2026, 12, 7, 0, 10, tzinfo=timezone.utc)), 6)
        self.assertEqual(sl.weekly_target(CONFIG, datetime(2026, 12, 10, 12, tzinfo=timezone.utc)), 23)
        self.assertEqual(sl.weekly_target(CONFIG, datetime(2026, 12, 13, 23, tzinfo=timezone.utc)), 40)

    def test_plan_fills_empty_boards_tops_up_and_respects_hidden_boards(self):
        jobs = {j.board: j for j in sl.jobs_for(NOW, CONFIG, {"all", "week"}, list(sl.LIVE_MODES), ["en", "uk"])}
        self.assertEqual(len(jobs), 12)
        all_time = jobs["timed5-en-all"]
        seeds = sl.plan_job(all_time, {}, NOW, CONFIG, HANDLES)
        self.assertEqual(len(seeds), 150)
        self.assertEqual((seeds[0].id, seeds[-1].id), ("seed_000", "seed_149"))
        self.assertTrue(all(s.timeMs == 300_000 for s in seeds))
        self.assertGreater(len({s.updatedAt.date() for s in seeds}), 25)
        self.assertEqual(seeds, sl.plan_job(all_time, {}, NOW, CONFIG, HANDLES), "deterministic per board and day")
        self.assertEqual(len(sl.plan_job(all_time, {"seedCount": 140}, NOW, CONFIG, HANDLES)), 10)
        self.assertEqual(sl.plan_job(all_time, {"seedCount": 150}, NOW, CONFIG, HANDLES), [])
        self.assertEqual(sl.plan_job(all_time, {"realCount": 100}, NOW, CONFIG, HANDLES), [])
        self.assertEqual(sl.plan_job(all_time, {"seedsHidden": True}, NOW, CONFIG, HANDLES), [])
        week = sl.plan_job(jobs["timed2-uk-week-2026-50"], {}, NOW, CONFIG, HANDLES)
        self.assertEqual(len(week), 40)
        self.assertTrue(all(datetime(2026, 12, 7, tzinfo=timezone.utc) <= s.updatedAt <= NOW for s in week))

    def test_daily_plan_matches_the_typescript_plan(self):
        # DAILY_VECTOR_EN/_UK in functions/test/unit/seeds.test.ts: planDailySeeds(day 13, lang, 25 seeds, makeRng(7)).
        def head(lang):
            seeds = sl.plan_daily_seeds(13, lang, 25, 0, sl.Mulberry32(7), CONFIG, HANDLES)
            return [(s.nickname, s.score, s.timeMs, s.to_json()["updatedAt"]) for s in seeds[:3]]
        self.assertEqual(head("en"), [
            ("JollyFalcon7", 5, 83062, "2026-12-13T05:45:29.536000Z"),
            ("BraveFinch73", 4, 177476, "2026-12-13T08:49:51.622000Z"),
            ("SilverGecko53", 5, 163066, "2026-12-13T03:26:51.998000Z"),
        ])
        self.assertEqual(head("uk"), [
            ("Артем7", 5, 97999, "2026-12-13T11:11:22.499000Z"),
            ("Остап55", 5, 161958, "2026-12-13T12:26:29.979000Z"),
            ("Наталя37", 5, 300593, "2026-12-13T05:56:26.902000Z"),
        ])

    def test_daily_boards_use_the_board_language_for_nicknames(self):
        cyrillic = lambda s: any("\u0400" <= ch <= "\u04ff" for ch in s.nickname)
        en = sl.plan_daily_seeds(13, "en", 25, 0, sl.Mulberry32(3), CONFIG, HANDLES)
        uk = sl.plan_daily_seeds(13, "uk", 25, 0, sl.Mulberry32(3), CONFIG, HANDLES)
        self.assertFalse(any(cyrillic(s) for s in en))
        self.assertGreater(sum(cyrillic(s) for s in uk), 12)

    def test_daily_seeds_are_mostly_five_words_and_beatable(self):
        daily = CONFIG["daily"]
        rng = sl.Mulberry32(42)
        solved = [sl.daily_solved(daily, rng) for _ in range(4000)]
        self.assertGreater(solved.count(5) / 4000, 0.65)
        self.assertTrue(set(solved) <= {3, 4, 5})
        times = sorted(sl.daily_time_ms(daily, rng) for _ in range(4000))
        self.assertGreaterEqual(times[0], daily["minSeconds"] * 1000)
        self.assertLessEqual(times[-1], daily["maxSeconds"] * 1000)
        self.assertLess(abs(times[2000] - daily["medianSeconds"] * 1000), 10_000)

    def test_daily_jobs_default_to_today_and_tomorrow(self):
        self.assertEqual(sl.daily_number(NOW), 13)
        self.assertEqual(sl.daily_number(datetime(2026, 12, 1, tzinfo=timezone.utc)), 1)
        self.assertEqual(sl.daily_number(datetime(2027, 1, 1, tzinfo=timezone.utc)), 32)
        jobs = sl.jobs_for(NOW, CONFIG, {"daily"}, list(sl.LIVE_MODES), ["en", "uk"])
        self.assertEqual([j.board for j in jobs], ["daily-13-en", "daily-13-uk", "daily-14-en", "daily-14-uk"])
        self.assertEqual([(j.lang, j.number) for j in jobs], [("en", 13), ("uk", 13), ("en", 14), ("uk", 14)])
        self.assertEqual([j.board for j in sl.jobs_for(NOW, CONFIG, {"daily"}, [], ["uk"], [20])], ["daily-20-uk"])
        jobs = [j for j in jobs if j.lang == "en"]
        seeds = sl.plan_job(jobs[1], {}, NOW, CONFIG, HANDLES)
        self.assertEqual(len(seeds), 25)
        self.assertEqual((seeds[0].id, seeds[-1].id), ("seed_000", "seed_024"))
        start = datetime(2026, 12, 14, tzinfo=timezone.utc)
        self.assertTrue(all(start <= s.updatedAt < start + sl.DAY for s in seeds))
        self.assertTrue(all(1 <= s.score <= 5 for s in seeds))
        self.assertEqual(sl.plan_job(jobs[1], {"seedCount": 25}, NOW, CONFIG, HANDLES), [])
        self.assertEqual(sl.plan_job(jobs[1], {"realCount": 100}, NOW, CONFIG, HANDLES), [])
        self.assertEqual(len(sl.plan_job(jobs[1], {"seedCount": 20}, NOW, CONFIG, HANDLES)), 5)

    def test_daily_dry_run(self):
        result = subprocess.run([sys.executable, str(Path(sl.__file__)), "--dry-run", "--now", "2026-12-13T00:10:00Z",
                                 "--periods", "daily", "--daily", "13,14"],
                                capture_output=True, text=True, check=True)
        for board in ("daily-13-en", "daily-13-uk", "daily-14-en", "daily-14-uk"):
            self.assertIn(board, result.stdout)
        self.assertNotIn("timed", result.stdout)
        plan = json.loads((sl.OUT / "daily-14-uk.json").read_text(encoding="utf-8"))
        self.assertEqual(len(plan), 25)
        self.assertTrue(all(row["isSeed"] and row["timeMs"] >= CONFIG["daily"]["minSeconds"] * 1000 for row in plan))

    def test_dry_run_writes_plans_and_touches_no_firestore(self):
        result = subprocess.run([sys.executable, str(Path(sl.__file__)), "--dry-run", "--now", "2026-12-13T10:00:00Z",
                                 "--periods", "all", "--modes", "timed2", "--languages", "uk"],
                                capture_output=True, text=True, check=True)
        self.assertIn("timed2-uk-all", result.stdout)
        self.assertIn("nothing written", result.stdout)
        plan = json.loads((sl.OUT / "timed2-uk-all.json").read_text(encoding="utf-8"))
        self.assertEqual(len(plan), 150)
        self.assertTrue(all(row["isSeed"] for row in plan))


if __name__ == "__main__":
    unittest.main()
