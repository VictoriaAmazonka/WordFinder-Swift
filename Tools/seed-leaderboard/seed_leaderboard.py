#!/usr/bin/env python3
"""Seeded starting results for the global rating (Phase 6) and the Daily Challenge boards (Phase 7).

Writes seed entries (isSeed: true) to leaderboards/{boardId}/entries/seed_NNN with the same rules as the scheduled
function refreshSeeds (functions/src/seeds.ts, functions/src/leaderboard.ts) and the same settings
(functions/seed-config.json, functions/data/handles.json):

- scores: log-normal per mode (median, sigma), resampled above the 90th percentile, at least 1 word;
- nicknames: generated handles (Adjective+Noun+number, or a common first name + number), never real people;
- updatedAt: spread over the past `allTimeSpreadDays` (all time) or the current ISO week so far (weekly boards);
- boards with `hideSeedsAtRealEntries` real entries get no seeds (and hide theirs);
- daily boards daily-{n}-{lang} (n = 1 on 2026-12-01 UTC, one board per word language): `dailyCount` seeds per board,
  solved words from `daily.solved`, times log-normal around `daily.medianSeconds` within [minSeconds, maxSeconds]
  (seeds stay beatable), nicknames of the board's language, updatedAt within the board's UTC day. By default today's and
  tomorrow's (UTC) in every language, like refreshSeeds; `--daily N[,M...]` picks days, `--languages` the languages.

Usage:
  python3 Tools/seed-leaderboard/seed_leaderboard.py --dry-run            # plan only, writes build/seed-leaderboard/
  python3 Tools/seed-leaderboard/seed_leaderboard.py --dry-run --periods daily --daily 13,14   # daily boards only
  Tools/seed-leaderboard/.venv/bin/python Tools/seed-leaderboard/seed_leaderboard.py \\
      --credentials ~/.config/wordfinder/firebase-admin.json              # real run (Admin SDK)

The scheduled function keeps boards topped up after deploy; this tool is for the first fill before launch and for
re-seeding a project by hand. Stdlib only, except firebase-admin for a real run.
"""
from __future__ import annotations

import argparse
import json
import math
import sys
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CONFIG = ROOT / "functions" / "seed-config.json"
HANDLES = ROOT / "functions" / "data" / "handles.json"
OUT = ROOT / "build" / "seed-leaderboard"

LIVE_MODES = {"timed2": 120, "timed5": 300, "timed10": 600}
DAILY_EPOCH = datetime(2026, 12, 1, tzinfo=timezone.utc)   # day 1 (functions/src/boards.ts DAILY_EPOCH_MS)
Z_90 = 1.2815515655446004
DAY = timedelta(days=1)


# ---------------------------------------------------------------- RNG (same as seeds.ts: mulberry32, Box–Muller)

class Mulberry32:
    def __init__(self, seed: int) -> None:
        self.a = seed & 0xFFFFFFFF

    def __call__(self) -> float:
        self.a = (self.a + 0x6D2B79F5) & 0xFFFFFFFF
        t = self.a
        t = _imul(t ^ (t >> 15), t | 1)
        t ^= (t + _imul(t ^ (t >> 7), t | 61)) & 0xFFFFFFFF
        return ((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296


def _imul(a: int, b: int) -> int:
    return (a * b) & 0xFFFFFFFF


def fnv1a(text: str) -> int:
    """hash32 in nickname.ts (over UTF-16 code units; board ids and dates are ASCII)."""
    h = 0x811C9DC5
    for ch in text:
        h ^= ord(ch)
        h = _imul(h, 0x01000193)
    return h


def normal(rng) -> float:
    u = max(rng(), sys.float_info.epsilon)
    v = rng()
    return math.sqrt(-2 * math.log(u)) * math.cos(2 * math.pi * v)


def js_round(x: float) -> int:
    """Math.round: halves go up."""
    return math.floor(x + 0.5)


# ---------------------------------------------------------------- planning

def score_cap(mode_config: dict, cap_percentile: float = 0.9) -> int:
    if abs(cap_percentile - 0.9) > 1e-9:
        raise ValueError("only the 90th percentile cap is supported")
    return math.floor(mode_config["median"] * math.exp(Z_90 * mode_config["sigma"]))


def seed_score(mode_config: dict, rng, cap_percentile: float = 0.9) -> int:
    cap = score_cap(mode_config, cap_percentile)
    for _ in range(100):
        score = js_round(mode_config["median"] * math.exp(mode_config["sigma"] * normal(rng)))
        if score <= cap:
            return max(1, score)
    return max(1, js_round(mode_config["median"]))


def pick(items: list, rng):
    return items[math.floor(rng() * len(items))]


def seed_nickname(lang: str, handles: dict, rng) -> str:
    roll = rng()
    number = 1 + math.floor(rng() * 99)
    if lang == "uk" and roll < 0.55:
        return f"{pick(handles['namesUk'], rng)}{number}"
    if roll < 0.75:
        return f"{pick(handles['adjectives'], rng)}{pick(handles['nouns'], rng)}{number}"
    return f"{pick(handles['namesUk'] if lang == 'uk' else handles['namesEn'], rng)}{number}"


@dataclass
class Seed:
    id: str
    nickname: str
    score: int
    timeMs: int
    updatedAt: datetime

    def to_json(self) -> dict:
        return {"id": self.id, "nickname": self.nickname, "score": self.score, "timeMs": self.timeMs,
                "updatedAt": self.updatedAt.isoformat().replace("+00:00", "Z"), "isSeed": True}


def plan_seeds(mode: str, lang: str, count: int, start_index: int, start: datetime, end: datetime, rng,
               config: dict, handles: dict) -> list[Seed]:
    mode_config = config["modes"].get(mode)
    if not mode_config or mode not in LIVE_MODES:
        return []
    span_ms = max(0, int((end - start).total_seconds() * 1000))
    seeds = []
    for i in range(count):
        nickname = seed_nickname(lang, handles, rng)
        score = seed_score(mode_config, rng, config["capPercentile"])
        offset = math.floor(rng() * span_ms)
        seeds.append(Seed(id=f"seed_{start_index + i:03d}", nickname=nickname, score=score,
                          timeMs=LIVE_MODES[mode] * 1000, updatedAt=start + timedelta(milliseconds=offset)))
    return seeds


def daily_solved(daily: dict, rng) -> int:
    roll = rng()
    total = 0.0
    for score, share in daily["solved"]:
        total += share
        if roll < total:
            return score
    return daily["solved"][-1][0]


def daily_time_ms(daily: dict, rng) -> int:
    for _ in range(100):
        seconds = daily["medianSeconds"] * math.exp(daily["sigma"] * normal(rng))
        if daily["minSeconds"] <= seconds <= daily["maxSeconds"]:
            return js_round(seconds * 1000)
    return js_round(daily["medianSeconds"] * 1000)


def daily_number(now: datetime) -> int:
    """Day number of the UTC date of `now` (1 on 2026-12-01)."""
    day = now.astimezone(timezone.utc).replace(hour=0, minute=0, second=0, microsecond=0)
    return (day - DAILY_EPOCH) // DAY + 1


def daily_start(number: int) -> datetime:
    return DAILY_EPOCH + (number - 1) * DAY


def plan_daily_seeds(number: int, lang: str, count: int, start_index: int, rng, config: dict,
                     handles: dict) -> list[Seed]:
    """Same draw order as planDailySeeds in seeds.ts: nickname, solved words, time, updatedAt."""
    start = daily_start(number)
    seeds = []
    for i in range(count):
        nickname = seed_nickname(lang, handles, rng)
        score = daily_solved(config["daily"], rng)
        time_ms = daily_time_ms(config["daily"], rng)
        offset = math.floor(rng() * 86_400_000)
        seeds.append(Seed(id=f"seed_{start_index + i:03d}", nickname=nickname, score=score, timeMs=time_ms,
                          updatedAt=start + timedelta(milliseconds=offset)))
    return seeds


def iso_week_period(now: datetime) -> str:
    year, week, _ = now.astimezone(timezone.utc).isocalendar()
    return f"week-{year}-{week:02d}"


def week_start(now: datetime) -> datetime:
    day = now.astimezone(timezone.utc).replace(hour=0, minute=0, second=0, microsecond=0)
    return day - timedelta(days=day.weekday())


def weekly_target(config: dict, now: datetime) -> int:
    days = (now - week_start(now)) // DAY + 1
    return min(config["weeklyCount"], math.ceil(config["weeklyCount"] * days / 7))


@dataclass
class Job:
    board: str
    mode: str          # "daily" for daily boards
    lang: str
    period: str        # all | week | daily
    target: int
    start: datetime
    number: int | None = None


def jobs_for(now: datetime, config: dict, periods: set[str], modes: list[str], langs: list[str],
             daily_numbers: list[int] | None = None) -> list[Job]:
    jobs = []
    if "daily" in periods:
        today = daily_number(now)
        for n in daily_numbers if daily_numbers is not None else [today, today + 1]:
            if n < 1:
                continue
            for lang in langs:
                jobs.append(Job(f"daily-{n}-{lang}", "daily", lang, "daily", config["dailyCount"], daily_start(n), n))
    for lang in langs:
        for mode in modes:
            if mode not in LIVE_MODES or mode not in config["modes"]:
                continue
            if "all" in periods:
                jobs.append(Job(f"{mode}-{lang}-all", mode, lang, "all", config["allTimeCount"],
                                now - timedelta(days=config["allTimeSpreadDays"])))
            if "week" in periods:
                jobs.append(Job(f"{mode}-{lang}-{iso_week_period(now)}", mode, lang, "week",
                                weekly_target(config, now), week_start(now)))
    return jobs


def plan_job(job: Job, board: dict, now: datetime, config: dict, handles: dict) -> list[Seed]:
    """Seeds to add to one board, given its doc ({} when it does not exist yet)."""
    real = board.get("realCount", 0) or 0
    if board.get("seedsHidden") is True or real >= config["hideSeedsAtRealEntries"]:
        return []
    have = board.get("seedCount", 0) or 0
    missing = job.target - have
    if missing <= 0:
        return []
    start = job.start
    last = board.get("lastSeedAt")
    if job.period == "week" and isinstance(last, datetime) and last > start:
        start = last
    rng = Mulberry32(fnv1a(f"{job.board}|{now.astimezone(timezone.utc).date().isoformat()}"))
    if job.period == "daily":
        return plan_daily_seeds(job.number, job.lang, missing, have, rng, config, handles)
    return plan_seeds(job.mode, job.lang, missing, have, start, now, rng, config, handles)


# ---------------------------------------------------------------- I/O

def load_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def write_dry_run(plans: dict[str, list[Seed]]) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for board, seeds in plans.items():
        (OUT / f"{board}.json").write_text(
            json.dumps([s.to_json() for s in seeds], ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


def run_live(jobs: list[Job], now: datetime, config: dict, handles: dict, credentials: str | None) -> dict[str, int]:
    try:
        import firebase_admin
        from firebase_admin import credentials as fa_credentials, firestore
    except ImportError:
        sys.exit("firebase-admin is missing: python3 -m venv Tools/seed-leaderboard/.venv && "
                 "Tools/seed-leaderboard/.venv/bin/pip install -r Tools/seed-leaderboard/requirements.txt")
    cred = fa_credentials.Certificate(credentials) if credentials else fa_credentials.ApplicationDefault()
    firebase_admin.initialize_app(cred)
    db = firestore.client()
    added = {}
    for job in jobs:
        ref = db.collection("leaderboards").document(job.board)
        snapshot = ref.get()
        board = snapshot.to_dict() or {}
        seeds = plan_job(job, board, now, config, handles)
        added[job.board] = len(seeds)
        if not seeds:
            continue
        batch = db.batch()
        for seed in seeds:
            batch.set(ref.collection("entries").document(seed.id), {
                "nickname": seed.nickname, "score": seed.score, "timeMs": seed.timeMs,
                "updatedAt": seed.updatedAt, "isSeed": True})
        kind = ({"kind": "daily", "number": job.number, "lang": job.lang} if job.period == "daily"
                else {"mode": job.mode, "lang": job.lang, "period": job.period})
        batch.set(ref, {**kind, "seedCount": (board.get("seedCount", 0) or 0) + len(seeds),
                        "realCount": board.get("realCount", 0) or 0, "seedsHidden": False, "lastSeedAt": now},
                  merge=True)
        batch.commit()
    return added


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--dry-run", action="store_true", help="plan only (assumes empty boards), write build/seed-leaderboard/")
    parser.add_argument("--credentials", help="service-account key (outside the repo); default GOOGLE_APPLICATION_CREDENTIALS")
    parser.add_argument("--periods", default="all,week,daily",
                        help="any of all, week, daily (default all,week,daily)")
    parser.add_argument("--daily", help="daily day numbers, e.g. 13,14 (default today's and tomorrow's UTC day)")
    parser.add_argument("--modes", default=",".join(LIVE_MODES), help="default timed2,timed5,timed10")
    parser.add_argument("--languages", default=None, help="default from seed-config.json (en,uk)")
    parser.add_argument("--now", help="ISO time to plan for (default: now, UTC)")
    args = parser.parse_args(argv)

    config, handles = load_json(CONFIG), load_json(HANDLES)
    now = datetime.fromisoformat(args.now.replace("Z", "+00:00")) if args.now else datetime.now(timezone.utc)
    if now.tzinfo is None:
        now = now.replace(tzinfo=timezone.utc)
    langs = args.languages.split(",") if args.languages else config["languages"]
    numbers = [int(n) for n in args.daily.split(",")] if args.daily else None
    if numbers is not None and min(numbers) < 1:
        parser.error("--daily: day numbers start at 1 (2026-12-01)")
    jobs = jobs_for(now, config, set(args.periods.split(",")), args.modes.split(","), langs, numbers)

    if args.dry_run:
        plans = {job.board: plan_job(job, {}, now, config, handles) for job in jobs}
        write_dry_run(plans)
        for board, seeds in plans.items():
            scores = sorted((s.score for s in seeds), reverse=True)
            median = scores[len(scores) // 2] if scores else "-"
            print(f"{board:28} {len(seeds):4} seeds  top {scores[0] if scores else '-':>3}  median {median}")
        print(f"Dry run: nothing written to Firestore. Plans in {OUT.relative_to(ROOT)}/")
        return 0

    added = run_live(jobs, now, config, handles, args.credentials)
    for board, count in added.items():
        print(f"{board:28} +{count}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
