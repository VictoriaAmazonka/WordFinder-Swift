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
