#!/usr/bin/env python3
"""wordgen: checks the word content in Content/ and builds the bundled Words.db from it.

Not shipped with the app. check/build/verify/stats/daily --dry-run use the Python 3 standard library only (3.9+);
publish and daily need firebase-admin in Tools/wordgen/.venv (see Tools/wordgen/README.md) unless --dry-run.

    python3 Tools/wordgen/wordgen.py check            # validate Content/*.csv (exit 1 on errors)
    python3 Tools/wordgen/wordgen.py build            # check, then write Words.db, Content/manifest.json and
                                                      #   WordFinder/Resources/ContentVersion.json
    python3 Tools/wordgen/wordgen.py verify           # CI: Words.db, manifest and ContentVersion.json match the CSVs
    python3 Tools/wordgen/wordgen.py stats            # counts per language, category and difficulty
    python3 Tools/wordgen/wordgen.py publish --dry-run                 # write packs to build/publish/, upload nothing
    Tools/wordgen/.venv/bin/python Tools/wordgen/wordgen.py publish --credentials ~/.config/wordfinder/firebase-admin.json
    python3 Tools/wordgen/wordgen.py daily --dry-run                   # write daily/{n} docs to build/daily/
    Tools/wordgen/.venv/bin/python Tools/wordgen/wordgen.py daily --credentials ~/.config/wordfinder/firebase-admin.json

daily (Phase 7, Docs/Firebase.md): Firestore daily/{n} for --days days (default 14) from --from (default today UTC),
n = 1 on 2026-12-01. Words come from the daily pool (live rows with is_daily = 1) with the same deterministic pick as
the app's offline fallback. Past days are never published; a published day with other words is an error unless --force.

publish (Phase 4, Docs/Firebase.md): one FULL pack per language, Storage content/{lang}/v{N}.json (compact UTF-8
JSON: format, lang, version, categories, corrections, words sorted by id, retired rows included), then the
Firestore doc content/manifest {format, version, minAppBuild, publishedAt, packs: [{lang, path, sha256, count,
bytes}]}. N is Content/manifest.json "version". Packs go up first, the manifest last. It refuses when the remote
version is newer, when a pack path already holds other bytes, or when Content/manifest.json is stale.

Content/{en,uk}.csv columns:
    id, word, clue, easier_clue, translation, category, complexity, is_pro, is_daily, added_in, retired
  - id:          stable forever. 1-683 are the 1.x words; new words use 1001 and up. Never renumber or reuse.
  - category:    id from Content/categories.csv (shared by both languages).
  - complexity:  easy | medium | hard.
  - is_pro:      0 = free word, 1 = Premium.
  - is_daily:    1 = in the Daily Challenge pool (Phase 7): only live, is_pro = 1, easy/medium, 4-8 letters
                 (`check` enforces it and a pool of at least 300). Changing the pool reshuffles the offline picks
                 of future days; published daily/{n} docs keep theirs.
  - added_in:    content version that first shipped the row (1 = the 1.x database).
  - retired:     empty for live words; otherwise the reason. Retired rows stay in the database (progress is
                 keyed by id) but the app never deals them. Use this instead of deleting or changing a word.
Content/categories.csv columns: id, name_en, name_uk, is_free
Content/corrections.csv columns: lang, id, old_word, new_word, reason — the only allowed word changes for an
  existing id: spelling fixes of the SAME word (typo, Russianism). A word with a different meaning gets a new id.
  Case changes need no entry.
"""
from __future__ import annotations

import argparse
import collections
import csv
import hashlib
import io
import json
import os
import re
import sqlite3
import subprocess
import sys
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
CONTENT = os.path.join(ROOT, "Content")
DB_PATH = os.path.join(ROOT, "WordFinder", "Resources", "Words.db")
MANIFEST = os.path.join(CONTENT, "manifest.json")
CONTENT_VERSION = os.path.join(ROOT, "WordFinder", "Resources", "ContentVersion.json")
PUBLISH_OUT = os.path.join(ROOT, "build", "publish")   # gitignored

LANGS = {
    # lang: (csv file, table suffix, alphabet) — alphabets match Language.alphabet in the app.
    "en": ("en.csv", "", set("ABCDEFGHIJKLMNOPQRSTUVWXYZ")),
    "uk": ("uk.csv", "_uk_UA", set("АБВГҐДЕЄЖЗИІЇЙКЛМНОПРСТУФХЦЧШЩЬЮЯ")),
}
COLUMNS = ["id", "word", "clue", "easier_clue", "translation", "category", "complexity",
           "is_pro", "is_daily", "added_in", "retired"]
CATEGORY_COLUMNS = ["id", "name_en", "name_uk", "is_free"]
COMPLEXITY = {"easy": 0, "medium": 1, "hard": 2}
LEGACY_MAX_ID = 683          # ids of the 1.x database
NEW_MIN_ID = 1001            # first id for words added in 2.x
MIN_LEN, MAX_LEN_5x5 = 4, 10  # longer words are tagged for the 6x6 grid
MAX_CLUE_WORDS = 12
MIN_CATEGORY_WORDS = 50
FREE_CATEGORIES = 5           # categories open to free players (the app locks the rest, Phase 5)
DAILY_MIN_LEN, DAILY_MAX_LEN = 4, 8   # daily pool rule (Phase 7): live, is_pro = 1, easy/medium, 4-8 letters
MIN_DAILY_POOL = 300
LETTER_COUNT = re.compile(r"\d+\s*(letter|літер|букв)", re.IGNORECASE)
CLUE_TOKENS = re.compile(r"[\w'’ʼ-]+")


# ---------------------------------------------------------------- loading

def read_csv_text(text: str) -> list[dict]:
    reader = csv.DictReader(io.StringIO(text))
    return [dict(row) for row in reader]


def load_categories(path: str | None = None) -> list[dict]:
    with open(path or os.path.join(CONTENT, "categories.csv"), encoding="utf-8", newline="") as f:
        rows = list(csv.DictReader(f))
    for r in rows:
        r["id"] = int(r["id"])
        r["is_free"] = int(r["is_free"] or 0)
    return rows


def load_words(lang: str, folder: str | None = None) -> list[dict]:
    with open(os.path.join(folder or CONTENT, LANGS[lang][0]), encoding="utf-8", newline="") as f:
        return read_csv_text(f.read())


def write_words(lang: str, rows: list[dict], folder: str | None = None) -> None:
    rows = sorted(rows, key=lambda r: int(r["id"]))
    with open(os.path.join(folder or CONTENT, LANGS[lang][0]), "w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=COLUMNS, lineterminator="\n")
        w.writeheader()
        for r in rows:
            w.writerow({c: r.get(c, "") for c in COLUMNS})


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


def git_show(ref: str, path: str) -> bytes | None:
    try:
        return subprocess.run(["git", "-C", ROOT, "show", f"{ref}:{path}"], capture_output=True, check=True).stdout
    except (subprocess.CalledProcessError, FileNotFoundError):
        return None


# ---------------------------------------------------------------- checks

def norm(word: str) -> str:
    return word.strip().lower()


def stem(word: str) -> str:
    """The first 4 letters of short words, the first 5 of longer ones."""
    w = norm(word)
    return w[:4] if len(w) <= 5 else w[:5]


def clue_problems(clue: str, word: str, translation: str) -> list[str]:
    problems = []
    text = clue.strip()
    if not text:
        return ["empty"]
    low = text.lower()
    if norm(word) in low:
        problems.append("contains the word")
    elif len(norm(word)) >= MIN_LEN and stem(word) in low:
        problems.append(f"contains '{stem(word)}'")
    if translation and len(norm(translation)) >= 3 and re.search(r"(?<!\w)" + re.escape(norm(translation)) + r"(?!\w)", low):
        problems.append("contains the translation")
    n = len(CLUE_TOKENS.findall(text))
    if n > MAX_CLUE_WORDS:
        problems.append(f"{n} words (max {MAX_CLUE_WORDS})")
    if LETTER_COUNT.search(text):
        problems.append("mentions a letter count")
    return problems


def load_corrections() -> set[tuple[str, int, str, str]]:
    path = os.path.join(CONTENT, "corrections.csv")
    if not os.path.exists(path):
        return set()
    with open(path, encoding="utf-8", newline="") as f:
        return {(r["lang"], int(r["id"]), norm(r["old_word"]), norm(r["new_word"])) for r in csv.DictReader(f)}


def baseline_ids(lang: str, ref: str) -> dict[int, str]:
    """Id -> word in the previous content: the CSV at `ref`, else the Words.db at `ref`."""
    data = git_show(ref, f"Content/{LANGS[lang][0]}")
    if data is not None:
        return {int(r["id"]): r["word"] for r in read_csv_text(data.decode("utf-8"))}
    blob = git_show(ref, "WordFinder/Resources/Words.db")
    if blob is None:
        return {}
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "base.db")
        with open(path, "wb") as f:
            f.write(blob)
        con = sqlite3.connect(path)
        rows = con.execute(f"SELECT Id, Word FROM GameWords{LANGS[lang][1]}").fetchall()
        con.close()
    return {i: w for i, w in rows}


def check(baseline_ref: str | None = "HEAD", quiet=False) -> tuple[list[str], list[str]]:
    errors: list[str] = []
    warnings: list[str] = []
    categories = load_categories()
    cat_ids = {c["id"] for c in categories}
    if len(cat_ids) != len(categories):
        errors.append("categories.csv: duplicate id")
    for c in categories:
        if not c["name_en"].strip() or not c["name_uk"].strip():
            errors.append(f"categories.csv: category {c['id']} needs name_en and name_uk")
        if c["is_free"] not in (0, 1):
            errors.append(f"categories.csv: category {c['id']} is_free must be 0 or 1")
    if (free := sum(1 for c in categories if c["is_free"] == 1)) != FREE_CATEGORIES:
        errors.append(f"categories.csv: {free} free categories (must be {FREE_CATEGORIES})")

    for lang, (_, _, alphabet) in LANGS.items():
        rows = load_words(lang)
        where = f"{lang}.csv"
        seen_ids: set[int] = set()
        seen_words: dict[str, int] = {}
        per_category = collections.Counter()
        daily_pool = 0
        for r in rows:
            try:
                rid = int(r["id"])
            except ValueError:
                errors.append(f"{where}: bad id {r['id']!r}")
                continue
            tag = f"{where} id {rid}"
            if rid in seen_ids:
                errors.append(f"{tag}: duplicate id")
            seen_ids.add(rid)
            if LEGACY_MAX_ID < rid < NEW_MIN_ID or rid < 1:
                errors.append(f"{tag}: ids {LEGACY_MAX_ID + 1}-{NEW_MIN_ID - 1} are never used")
            if r["complexity"] not in COMPLEXITY:
                errors.append(f"{tag}: complexity must be easy/medium/hard")
            for col in ("is_pro", "is_daily"):
                if r[col] not in ("0", "1"):
                    errors.append(f"{tag}: {col} must be 0 or 1")
            if not r["added_in"].isdigit():
                errors.append(f"{tag}: added_in must be a number")
            try:
                if int(r["category"]) not in cat_ids:
                    errors.append(f"{tag}: unknown category {r['category']}")
            except ValueError:
                errors.append(f"{tag}: bad category {r['category']!r}")
            if r["retired"].strip():
                if r["is_daily"] == "1":
                    warnings.append(f"{tag}: retired row has is_daily = 1 (left out of the daily pool)")
                continue  # kept for progress only; the rules below apply to live words

            word = r["word"].strip()
            letters = word.upper()
            if not word or not set(letters) <= alphabet:
                errors.append(f"{tag}: '{word}' has characters outside the {lang} alphabet")
            if len(word) < MIN_LEN:
                (warnings if rid <= LEGACY_MAX_ID else errors).append(
                    f"{tag}: '{word}' is shorter than {MIN_LEN} letters" + (" (1.x word, kept)" if rid <= LEGACY_MAX_ID else ""))
            key = norm(word)
            if key in seen_words:
                errors.append(f"{tag}: '{word}' duplicates id {seen_words[key]}")
            seen_words[key] = rid
            for col in ("clue", "easier_clue", "translation"):
                if not r[col].strip():
                    errors.append(f"{tag}: {col} is empty")
            for col in ("clue", "easier_clue"):
                for p in clue_problems(r[col], word, r["translation"]):
                    errors.append(f"{tag} ({word}): {col} {p}")
            if r["clue"].strip() and r["clue"].strip() == r["easier_clue"].strip():
                errors.append(f"{tag}: easier_clue equals clue")
            if r["category"].isdigit():
                per_category[int(r["category"])] += 1
            if r["is_daily"] == "1":
                if fits_daily(r):
                    daily_pool += 1
                else:
                    errors.append(f"{tag} ({word}): is_daily = 1 needs is_pro = 1, easy or medium and "
                                  f"{DAILY_MIN_LEN}-{DAILY_MAX_LEN} letters")

        if daily_pool < MIN_DAILY_POOL:
            errors.append(f"{where}: daily pool has {daily_pool} live words (min {MIN_DAILY_POOL})")
        for c in categories:
            if per_category[c["id"]] < MIN_CATEGORY_WORDS:
                errors.append(f"{where}: category {c['id']} {c['name_' + lang]} has {per_category[c['id']]} live words (min {MIN_CATEGORY_WORDS})")

        if baseline_ref:
            corrections = load_corrections()
            base = baseline_ids(lang, baseline_ref)
            current = {int(r["id"]): r["word"] for r in rows if r["id"].isdigit()}
            for rid, word in base.items():
                if rid not in current:
                    errors.append(f"{where}: id {rid} ('{word}') was removed; retire it instead")
                elif norm(current[rid]) != norm(word) and (lang, rid, norm(word), norm(current[rid])) not in corrections:
                    errors.append(f"{where}: id {rid} changed from '{word}' to '{current[rid]}'; ids are never reused "
                                  "(a spelling fix of the same word goes in Content/corrections.csv)")
            if not base and not quiet:
                warnings.append(f"{where}: no baseline at {baseline_ref}; id stability not checked")
    return errors, warnings


def fits_daily(r: dict) -> bool:
    """The Phase 7 daily pool rule (phase7 contract): live, Premium, easy or medium, 4-8 letters."""
    return (not r["retired"].strip() and r["is_pro"] == "1" and r["complexity"] in ("easy", "medium")
            and DAILY_MIN_LEN <= len(r["word"].strip()) <= DAILY_MAX_LEN)


def report(errors, warnings, quiet=False) -> bool:
    if not quiet:
        for w in warnings:
            print("warning:", w)
    for e in errors:
        print("error:", e)
    print(f"{len(errors)} errors, {len(warnings)} warnings")
    return not errors


# ---------------------------------------------------------------- build

def create_schema(con: sqlite3.Connection) -> None:
    for lang, (_, s, _) in LANGS.items():
        con.execute(f"""CREATE TABLE "GameWordCategories{s}" (
    "Id" INTEGER NOT NULL CONSTRAINT "PK_GameWordCategories{s}" PRIMARY KEY AUTOINCREMENT,
    "Name" TEXT NULL,
    "IsFree" INTEGER NOT NULL DEFAULT 0
)""")
        con.execute(f"""CREATE TABLE "GameWords{s}" (
    "Id" INTEGER NOT NULL CONSTRAINT "PK_GameWords{s}" PRIMARY KEY AUTOINCREMENT,
    "Word" TEXT NULL,
    "Description" TEXT NULL,
    "IsPlayed" INTEGER NOT NULL,
    "IsAnswered" INTEGER NOT NULL,
    "IsPro" INTEGER NOT NULL,
    "CategoryId" INTEGER NULL,
    "Complexity" INTEGER NOT NULL,
    "EasierClue" TEXT NULL,
    "Translation" TEXT NULL,
    "AddedInVersion" INTEGER NULL,
    "IsDaily" INTEGER NOT NULL DEFAULT 0,
    "IsRetired" INTEGER NOT NULL DEFAULT 0,
    CONSTRAINT "FK_GameWords{s}_GameWordCategories{s}_CategoryId" FOREIGN KEY ("CategoryId") REFERENCES "GameWordCategories{s}" ("Id")
)""")
        con.execute(f'CREATE INDEX "IX_GameWords{s}_CategoryId" ON "GameWords{s}" ("CategoryId")')


def word_tuples(rows):
    for r in sorted(rows, key=lambda r: int(r["id"])):
        yield (int(r["id"]), r["word"].strip(), r["clue"].strip(), 0, 0, int(r["is_pro"]), int(r["category"]),
               COMPLEXITY[r["complexity"]], r["easier_clue"].strip() or None, r["translation"].strip() or None,
               int(r["added_in"]), int(r["is_daily"]), 1 if r["retired"].strip() else 0)


def build_db(path: str) -> None:
    if os.path.exists(path):
        os.remove(path)
    categories = load_categories()
    con = sqlite3.connect(path)
    con.execute("PRAGMA journal_mode = DELETE")
    create_schema(con)
    for lang, (_, s, _) in LANGS.items():
        con.executemany(f"INSERT INTO GameWordCategories{s} (Id, Name, IsFree) VALUES (?, ?, ?)",
                        [(c["id"], c["name_" + lang], int(c["is_free"]))
                         for c in sorted(categories, key=lambda c: c["id"])])
        con.executemany(f"""INSERT INTO GameWords{s} (Id, Word, Description, IsPlayed, IsAnswered, IsPro, CategoryId,
                            Complexity, EasierClue, Translation, AddedInVersion, IsDaily, IsRetired)
                            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""", list(word_tuples(load_words(lang))))
    # user_version 1 = "MAUI tables present": the app's Migrations add score tables (v2) and check the
    # v3 columns, which already exist here, on first launch.
    con.execute("PRAGMA user_version = 1")
    con.commit()
    con.execute("VACUUM")
    con.close()


def db_rows(path: str):
    con = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    out = {}
    for lang, (_, s, _) in LANGS.items():
        out[f"categories{s}"] = con.execute(f"SELECT Id, Name, IsFree FROM GameWordCategories{s} ORDER BY Id").fetchall()
        out[f"words{s}"] = con.execute(f"""SELECT Id, Word, Description, IsPlayed, IsAnswered, IsPro, CategoryId,
            Complexity, EasierClue, Translation, AddedInVersion, IsDaily, IsRetired FROM GameWords{s} ORDER BY Id""").fetchall()
    out["user_version"] = con.execute("PRAGMA user_version").fetchone()[0]
    con.close()
    return out


def stats() -> dict:
    categories = load_categories()
    result = {}
    for lang in LANGS:
        rows = [r for r in load_words(lang) if not r["retired"].strip()]
        by_cat = collections.Counter(int(r["category"]) for r in rows)
        result[lang] = {
            "count": len(rows),
            "retired": sum(1 for r in load_words(lang) if r["retired"].strip()),
            "free": sum(r["is_pro"] == "0" for r in rows),
            "byComplexity": dict(sorted(collections.Counter(r["complexity"] for r in rows).items(),
                                        key=lambda kv: COMPLEXITY[kv[0]])),
            "grid6x6": sum(len(r["word"].strip()) > MAX_LEN_5x5 for r in rows),
            "byCategory": {str(c["id"]): by_cat[c["id"]] for c in sorted(categories, key=lambda c: c["id"])},
            "freeByCategory": {str(c["id"]): n for c in sorted(categories, key=lambda c: c["id"])
                               if (n := sum(1 for r in rows if r["is_pro"] == "0" and int(r["category"]) == c["id"]))},
        }
    return result


def content_hashes() -> dict:
    return {name: sha256_file(os.path.join(CONTENT, name)) for name in ("categories.csv", "en.csv", "uk.csv")}


def content_version_json(version: int) -> str:
    """The bundled ContentVersion.json: tells the app which content version its Words.db carries."""
    return json.dumps({"version": version}, indent=2) + "\n"


def write_content_version(version: int) -> None:
    with open(CONTENT_VERSION, "w", encoding="utf-8") as f:
        f.write(content_version_json(version))


def build(args) -> int:
    errors, warnings = check(args.baseline, quiet=True)
    if not report(errors, warnings, quiet=True):
        print("build stopped: fix the errors first")
        return 1
    build_db(DB_PATH)
    old = {}
    if os.path.exists(MANIFEST):
        with open(MANIFEST, encoding="utf-8") as f:
            old = json.load(f)
    hashes = content_hashes()
    version = old.get("version", 1)
    if old.get("files") != hashes:
        version += 1
    manifest = {
        "version": version,
        "files": hashes,
        "database": {"path": "WordFinder/Resources/Words.db", "sha256": sha256_file(DB_PATH)},
        "categories": {str(c["id"]): {"en": c["name_en"], "uk": c["name_uk"], "free": bool(c["is_free"])}
                       for c in load_categories()},
        "languages": stats(),
    }
    with open(MANIFEST, "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
        f.write("\n")
    write_content_version(version)
    print(f"wrote {os.path.relpath(DB_PATH, ROOT)}, Content/manifest.json and "
          f"{os.path.relpath(CONTENT_VERSION, ROOT)} (content version {version})")
    for lang, s in manifest["languages"].items():
        print(f"  {lang}: {s['count']} words, {s['free']} free, {s['byComplexity']}, retired {s['retired']}")
    return 0


def verify(args) -> int:
    errors, warnings = check(args.baseline, quiet=True)
    ok = report(errors, warnings, quiet=True)
    with tempfile.TemporaryDirectory() as tmp:
        fresh = os.path.join(tmp, "Words.db")
        build_db(fresh)
        if db_rows(fresh) != db_rows(DB_PATH):
            print("error: WordFinder/Resources/Words.db does not match Content/*.csv; run `wordgen build`")
            ok = False
    with open(MANIFEST, encoding="utf-8") as f:
        manifest = json.load(f)
    if manifest.get("files") != content_hashes():
        print("error: Content/manifest.json hashes are stale; run `wordgen build`")
        ok = False
    if manifest.get("languages") != stats():
        print("error: Content/manifest.json counts are stale; run `wordgen build`")
        ok = False
    if manifest.get("database", {}).get("sha256") != sha256_file(DB_PATH):
        print("error: Content/manifest.json database hash is stale; run `wordgen build`")
        ok = False
    rel = os.path.relpath(CONTENT_VERSION, ROOT)
    if not os.path.exists(CONTENT_VERSION):
        print(f"error: {rel} is missing; run `wordgen build`")
        ok = False
    else:
        with open(CONTENT_VERSION, encoding="utf-8") as f:
            if f.read() != content_version_json(manifest.get("version", 0)):
                print(f"error: {rel} does not match Content/manifest.json version; run `wordgen build`")
                ok = False
    print("verify:", "ok" if ok else "FAILED")
    return 0 if ok else 1


def print_stats(args) -> int:
    categories = {c["id"]: c for c in load_categories()}
    for lang, s in stats().items():
        print(f"== {lang}: {s['count']} live words ({s['retired']} retired), {s['free']} free, "
              f"{s['byComplexity']}, {s['grid6x6']} longer than {MAX_LEN_5x5} letters (6x6)")
        rows = [r for r in load_words(lang) if not r["retired"].strip()]
        for cid, n in s["byCategory"].items():
            c = categories[int(cid)]
            mix = collections.Counter(r["complexity"] for r in rows if r["category"] == cid)
            free = s["freeByCategory"].get(cid, 0)
            print(f"  {cid:>3} {c['name_' + lang]:<28} {n:>4}  e{mix['easy']:>3} m{mix['medium']:>3} h{mix['hard']:>3}"
                  f"  free {free:>3}{'  (free category)' if c['is_free'] else ''}")
    return 0


# ---------------------------------------------------------------- publish (Phase 4: remote word packs)

PACK_FORMAT = 1
DEFAULT_MIN_APP_BUILD = 20000   # CFBundleVersion of the first build that reads remote packs
PACK_CONTENT_TYPE = "application/json; charset=utf-8"
PACK_CACHE_CONTROL = "public, max-age=31536000, immutable"   # pack paths are versioned and never rewritten
MANIFEST_DOC = ("content", "manifest")   # Firestore collection, document
VENV_HINT = ("firebase-admin is not installed. Create the venv once:\n"
             "  python3 -m venv Tools/wordgen/.venv && Tools/wordgen/.venv/bin/pip install -r Tools/wordgen/requirements.txt\n"
             "then run: Tools/wordgen/.venv/bin/python Tools/wordgen/wordgen.py publish ...")


class PublishError(Exception):
    pass


def pack_path(lang: str, version: int) -> str:
    return f"content/{lang}/v{version}.json"


def pack_categories() -> list[dict]:
    return [{"id": c["id"], "name_en": c["name_en"].strip(), "name_uk": c["name_uk"].strip(), "is_free": c["is_free"]}
            for c in sorted(load_categories(), key=lambda c: c["id"])]


def pack_corrections(lang: str) -> list[dict]:
    path = os.path.join(CONTENT, "corrections.csv")
    if not os.path.exists(path):
        return []
    with open(path, encoding="utf-8", newline="") as f:
        rows = [r for r in csv.DictReader(f) if r["lang"].strip() == lang]
    return [{"id": int(r["id"]), "old_word": r["old_word"].strip(), "new_word": r["new_word"].strip()}
            for r in sorted(rows, key=lambda r: int(r["id"]))]


def pack_words(lang: str) -> list[dict]:
    out = []
    for r in sorted(load_words(lang), key=lambda r: int(r["id"])):
        out.append({
            "id": int(r["id"]), "word": r["word"].strip(), "clue": r["clue"].strip(),
            "easier_clue": r["easier_clue"].strip(), "translation": r["translation"].strip(),
            "category": int(r["category"]), "complexity": r["complexity"].strip(),
            "is_pro": int(r["is_pro"]), "is_daily": int(r["is_daily"]), "added_in": int(r["added_in"]),
            "retired": r["retired"].strip(),
        })
    return out


def encode_pack(pack: dict) -> bytes:
    """Compact UTF-8 JSON. The sha256 in the manifest is of exactly these bytes."""
    return json.dumps(pack, ensure_ascii=False, separators=(",", ":")).encode("utf-8")


def build_packs(version: int) -> list[dict]:
    """One FULL pack per language: every row (retired included), all categories, that language's corrections."""
    categories = pack_categories()
    packs = []
    for lang in LANGS:
        words = pack_words(lang)
        data = encode_pack({"format": PACK_FORMAT, "lang": lang, "version": version, "categories": categories,
                            "corrections": pack_corrections(lang), "words": words})
        packs.append({"lang": lang, "path": pack_path(lang, version), "data": data,
                      "sha256": hashlib.sha256(data).hexdigest(),
                      "count": sum(1 for w in words if not w["retired"]), "bytes": len(data)})
    return packs


def manifest_doc(version: int, min_app_build: int, packs: list[dict], published_at: str | None = None) -> dict:
    import datetime
    if published_at is None:
        published_at = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    return {"format": PACK_FORMAT, "version": version, "minAppBuild": min_app_build, "publishedAt": published_at,
            "packs": [{k: p[k] for k in ("lang", "path", "sha256", "count", "bytes")} for p in packs]}


def manifest_is_fresh() -> tuple[bool, dict]:
    if not os.path.exists(MANIFEST):
        return False, {}
    with open(MANIFEST, encoding="utf-8") as f:
        manifest = json.load(f)
    return manifest.get("files") == content_hashes() and manifest.get("languages") == stats(), manifest


def write_publish_output(out: str, packs: list[dict], doc: dict) -> list[str]:
    paths = []
    for p in packs:
        path = os.path.join(out, *p["path"].split("/"))
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(p["data"])
        paths.append(path)
    path = os.path.join(out, "manifest.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, indent=2)
        f.write("\n")
    paths.append(path)
    return paths


class FirebaseUploader:
    """The only code that talks to Firebase (Admin SDK). Tests pass a fake with the same four methods."""

    def __init__(self, credentials_path: str, bucket: str):
        try:
            import firebase_admin
            from firebase_admin import credentials, firestore, storage
        except ImportError as e:
            raise PublishError(VENV_HINT) from e
        app = firebase_admin.initialize_app(credentials.Certificate(credentials_path), {"storageBucket": bucket},
                                            name="wordgen-publish")
        self._db = firestore.client(app)
        self._bucket = storage.bucket(app=app)

    def _doc(self):
        return self._db.collection(MANIFEST_DOC[0]).document(MANIFEST_DOC[1])

    def read_manifest(self) -> dict | None:
        snap = self._doc().get()
        return snap.to_dict() if snap.exists else None

    def existing_pack(self, path: str) -> bytes | None:
        blob = self._bucket.get_blob(path)
        return None if blob is None else blob.download_as_bytes()

    def upload_pack(self, path: str, data: bytes) -> None:
        blob = self._bucket.blob(path)
        blob.cache_control = PACK_CACHE_CONTROL
        blob.upload_from_string(data, content_type=PACK_CONTENT_TYPE)

    def write_manifest(self, doc: dict) -> None:
        self._doc().set(doc)


def resolve_credentials(arg: str | None) -> str:
    path = arg or os.environ.get("GOOGLE_APPLICATION_CREDENTIALS")
    if not path:
        raise PublishError("no service-account key: pass --credentials PATH or set GOOGLE_APPLICATION_CREDENTIALS "
                           "(keep the key outside the repo, see Docs/Firebase.md)")
    path = os.path.expanduser(path)
    if not os.path.isfile(path):
        raise PublishError(f"service-account key not found: {path}")
    return path


def resolve_bucket(arg: str | None, credentials_path: str) -> str:
    bucket = arg or os.environ.get("WORDFINDER_STORAGE_BUCKET")
    if bucket:
        return bucket
    try:
        with open(credentials_path, encoding="utf-8") as f:
            project_id = json.load(f).get("project_id")
    except (OSError, ValueError):
        project_id = None
    if not project_id:
        raise PublishError("cannot read project_id from the key; pass --bucket NAME")
    return f"{project_id}.firebasestorage.app"


def upload(uploader, packs: list[dict], doc: dict, force: bool) -> str:
    """Packs first, the Firestore manifest last (the app only sees packs that are already in Storage).
    Returns "published" or "already published"; raises PublishError when it refuses."""
    version = doc["version"]
    remote = uploader.read_manifest()
    if remote:
        remote_version = int(remote.get("version", 0))
        if remote_version > version:
            raise PublishError(f"Firestore has content version {remote_version}, newer than local {version}. "
                               "Versions never go down: pull the latest Content/ and run `wordgen build`.")
        if remote_version == version:
            same = sorted((p.get("lang"), p.get("sha256")) for p in remote.get("packs", [])) == \
                   sorted((p["lang"], p["sha256"]) for p in packs)
            if same and not force:
                return "already published"
            if not same and not force:
                raise PublishError(f"version {version} is already published with different packs. Change Content/, "
                                   "run `wordgen build` (it bumps the version) and commit; or pass --force.")
    to_upload = []
    for p in packs:
        existing = uploader.existing_pack(p["path"])
        if existing is None:
            to_upload.append(p)
        elif existing != p["data"]:
            if not force:
                raise PublishError(f"{p['path']} already exists with different bytes; pack paths are immutable. "
                                   "Run `wordgen build` for a new version, or pass --force.")
            to_upload.append(p)
        else:
            print(f"  {p['path']}: already in Storage (same bytes)")
    for p in to_upload:
        uploader.upload_pack(p["path"], p["data"])
        print(f"  uploaded {p['path']} ({p['bytes']:,} bytes)")
    uploader.write_manifest(doc)
    print(f"  wrote Firestore {'/'.join(MANIFEST_DOC)} (version {version})")
    return "published"


def publish(args, uploader_factory=None) -> int:
    errors, warnings = check(args.baseline or None, quiet=True)
    if not report(errors, warnings, quiet=True):
        print("publish stopped: fix the errors first")
        return 1
    fresh, manifest = manifest_is_fresh()
    if not fresh:
        print("publish stopped: Content/manifest.json is stale for Content/*.csv. "
              "Run `python3 Tools/wordgen/wordgen.py build`, commit, then publish.")
        return 1
    version = int(manifest["version"])
    if not args.dry_run:
        try:
            dirty = subprocess.run(["git", "-C", ROOT, "status", "--porcelain", "--", CONTENT, DB_PATH, CONTENT_VERSION],
                                   capture_output=True, text=True, check=True).stdout.strip()
        except (subprocess.CalledProcessError, FileNotFoundError):
            dirty = ""
        if dirty:
            print("warning: Content/ or the bundled database has uncommitted changes; commit before publishing "
                  "so the published version matches git")
    try:
        credentials_path = bucket = None
        if not args.dry_run:
            credentials_path = resolve_credentials(args.credentials)
            bucket = resolve_bucket(args.bucket, credentials_path)
        packs = build_packs(version)
        doc = manifest_doc(version, args.min_app_build, packs)
        out = os.path.abspath(args.out or PUBLISH_OUT)
        paths = write_publish_output(out, packs, doc)
        print(f"content version {version}, minAppBuild {args.min_app_build}; wrote {os.path.relpath(out, ROOT)}/:")
        for p, path in zip(packs, paths):
            print(f"  {p['path']}  {p['bytes']:,} bytes  {p['count']} live words  sha256 {p['sha256']}")
        print(f"  {os.path.relpath(paths[-1], ROOT)}")
        if args.dry_run:
            print("dry run: nothing uploaded")
            return 0
        print(f"publishing to bucket {bucket} and Firestore {'/'.join(MANIFEST_DOC)}")
        uploader = (uploader_factory or FirebaseUploader)(credentials_path, bucket)
        result = upload(uploader, packs, doc, args.force)
    except PublishError as e:
        print("publish stopped:", e)
        return 1
    print(f"version {version}: {result}" + (" (nothing changed)" if result == "already published" else ""))
    return 0


# ---------------------------------------------------------------- daily (Phase 7: Daily Challenge)
#
# The pick is shared with the app (offline fallback) and must match it exactly: phase 7 contract.
#   pool(lang)  = ids of live rows with is_daily = 1, ascending
#   order(lang) = Fisher-Yates over the pool with SplitMix64(DAILY_SEED_BASE + langIndex), i from count-1 to 1
#   ids(n)      = 5 consecutive entries of order starting at ((n-1) * 5) % count, wrapping
#   seed(n)     = SplitMix64(n).next() >> 32
# Firestore daily/{n}: {number, date (UTC), seed, grid, words: {en, uk}, contentVersion, publishedAt}.

DAILY_EPOCH = (2026, 12, 1)                 # day n = 1 (UTC for the server and this tool)
DAILY_SEED_BASE = 0x5EEDDA1100000000
DAILY_LANG_INDEX = {"en": 0, "uk": 1}
DAILY_WORDS = 5
DAILY_GRID = 5
DAILY_DEFAULT_DAYS = 14
DAILY_COLLECTION = "daily"
DAILY_OUT = os.path.join(ROOT, "build", "daily")   # gitignored (build/)
DAILY_COMPARE = ("number", "date", "seed", "grid", "words")   # fields that make two daily docs "the same day"
MASK64 = (1 << 64) - 1


class SplitMix64:
    """Same as the app's Swift SplitMix64."""

    def __init__(self, seed: int):
        self.state = seed & MASK64

    def next(self) -> int:
        self.state = (self.state + 0x9E3779B97F4A7C15) & MASK64
        z = self.state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK64
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK64
        return z ^ (z >> 31)


def daily_pool(lang: str, rows: list[dict] | None = None) -> list[int]:
    rows = load_words(lang) if rows is None else rows
    return sorted(int(r["id"]) for r in rows if r["is_daily"] == "1" and not r["retired"].strip())


def daily_order(lang: str, pool: list[int]) -> list[int]:
    order = list(pool)
    rng = SplitMix64(DAILY_SEED_BASE + DAILY_LANG_INDEX[lang])
    for i in range(len(order) - 1, 0, -1):
        j = rng.next() % (i + 1)
        order[i], order[j] = order[j], order[i]
    return order


def daily_ids(order: list[int], n: int) -> list[int]:
    if not order:
        raise ValueError("empty daily pool")
    start = ((n - 1) * DAILY_WORDS) % len(order)
    return [order[(start + k) % len(order)] for k in range(DAILY_WORDS)]


def daily_seed(n: int) -> int:
    return SplitMix64(n).next() >> 32


def _date(value):
    import datetime
    return value if isinstance(value, datetime.date) else datetime.date.fromisoformat(value)


def day_number(day) -> int:
    """n for a calendar date (n = 1 on 2026-12-01). Dates before the epoch give n <= 0."""
    import datetime
    return (_date(day) - datetime.date(*DAILY_EPOCH)).days + 1


def day_date(n: int) -> str:
    import datetime
    return (datetime.date(*DAILY_EPOCH) + datetime.timedelta(days=n - 1)).isoformat()


def utc_today():
    import datetime
    return datetime.datetime.now(datetime.timezone.utc).date()


def daily_orders() -> dict[str, list[int]]:
    return {lang: daily_order(lang, daily_pool(lang)) for lang in LANGS}


def daily_doc(n: int, orders: dict[str, list[int]], content_version: int) -> dict:
    """The Firestore daily/{n} fields, without publishedAt (the writer adds it)."""
    return {"number": n, "date": day_date(n), "seed": daily_seed(n), "grid": DAILY_GRID,
            "words": {lang: daily_ids(orders[lang], n) for lang in LANGS}, "contentVersion": content_version}


def same_day(a: dict, b: dict) -> bool:
    return all(a.get(k) == b.get(k) for k in DAILY_COMPARE)


class FirebaseDailyWriter:
    """Writes daily/{n} with the Admin SDK (Firestore only). Tests pass a fake with read_daily/write_daily."""

    def __init__(self, credentials_path: str):
        try:
            import firebase_admin
            from firebase_admin import credentials, firestore
        except ImportError as e:
            raise PublishError(VENV_HINT.replace("publish ...", "daily ...")) from e
        app = firebase_admin.initialize_app(credentials.Certificate(credentials_path), name="wordgen-daily")
        self._firestore = firestore
        self._db = firestore.client(app)

    def _doc(self, n: int):
        return self._db.collection(DAILY_COLLECTION).document(str(n))

    def read_daily(self, n: int) -> dict | None:
        snap = self._doc(n).get()
        return snap.to_dict() if snap.exists else None

    def write_daily(self, n: int, doc: dict) -> None:
        self._doc(n).set({**doc, "publishedAt": self._firestore.SERVER_TIMESTAMP})


def upload_daily(writer, docs: list[dict], force: bool) -> dict[str, list[int]]:
    """Reads every day first; refuses (writes nothing) when a published day has other words, unless force.
    Returns {"written": [n...], "skipped": [n...]}."""
    plan, conflicts, skipped = [], [], []
    for doc in docs:
        existing = writer.read_daily(doc["number"])
        if existing is None:
            plan.append(doc)
        elif same_day(existing, doc):
            skipped.append(doc["number"])
        elif force:
            plan.append(doc)
        else:
            conflicts.append(doc["number"])
    if conflicts:
        raise PublishError(f"daily/{', '.join(map(str, conflicts))} already published with other words or seed. "
                           "Players may have played them; pass --force only if that day has not started anywhere.")
    for doc in plan:
        writer.write_daily(doc["number"], doc)
        print(f"  wrote Firestore {DAILY_COLLECTION}/{doc['number']} ({doc['date']})")
    for n in skipped:
        print(f"  {DAILY_COLLECTION}/{n}: already published (same words)")
    return {"written": [d["number"] for d in plan], "skipped": skipped}


def daily(args, uploader_factory=None, today=None) -> int:
    errors, warnings = check(args.baseline or None, quiet=True)
    if not report(errors, warnings, quiet=True):
        print("daily stopped: fix the errors first")
        return 1
    fresh, manifest = manifest_is_fresh()
    if not fresh:
        print("daily stopped: Content/manifest.json is stale for Content/*.csv. "
              "Run `python3 Tools/wordgen/wordgen.py build`, commit, then publish days.")
        return 1
    today = _date(today) if today is not None else utc_today()
    try:
        start = _date(args.date_from) if args.date_from else today
    except ValueError:
        print(f"daily stopped: --from must be YYYY-MM-DD, got {args.date_from!r}")
        return 1
    if args.days < 1:
        print("daily stopped: --days must be at least 1")
        return 1
    first = day_number(start)
    if first < 1:
        print(f"daily stopped: {start.isoformat()} is before day 1 ({day_date(1)})")
        return 1
    if start < today and not args.dry_run:
        print(f"daily stopped: {start.isoformat()} is before today ({today.isoformat()} UTC); "
              "past days are never published")
        return 1
    version = int(manifest["version"])
    orders = daily_orders()
    docs = [daily_doc(n, orders, version) for n in range(first, first + args.days)]
    out = os.path.abspath(args.out or DAILY_OUT)
    folder = os.path.join(out, DAILY_COLLECTION)
    os.makedirs(folder, exist_ok=True)
    for doc in docs:
        with open(os.path.join(folder, f"{doc['number']}.json"), "w", encoding="utf-8") as f:
            json.dump(doc, f, ensure_ascii=False, indent=2)
            f.write("\n")
    print(f"content version {version}, pool en {len(orders['en'])} / uk {len(orders['uk'])}; "
          f"days {first}-{first + args.days - 1} ({docs[0]['date']} to {docs[-1]['date']}); "
          f"wrote {os.path.relpath(folder, ROOT)}/")
    for doc in docs:
        print(f"  {doc['number']:>4} {doc['date']} seed {doc['seed']:>10}  en {doc['words']['en']}  uk {doc['words']['uk']}")
    if args.dry_run:
        print("dry run: nothing uploaded")
        return 0
    try:
        credentials_path = resolve_credentials(args.credentials)
        writer = (uploader_factory or FirebaseDailyWriter)(credentials_path)
        result = upload_daily(writer, docs, args.force)
    except PublishError as e:
        print("daily stopped:", e)
        return 1
    print(f"daily: {len(result['written'])} written, {len(result['skipped'])} already published")
    return 0


def make_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=["check", "build", "verify", "stats", "publish", "daily"])
    parser.add_argument("--baseline", default="HEAD",
                        help="git ref whose Content/*.csv (or Words.db) the ids are checked against; '' to skip")
    pub = parser.add_argument_group("publish")
    pub.add_argument("--dry-run", action="store_true", help="write the packs/days locally, upload nothing")
    pub.add_argument("--out", help="output folder (default build/publish/, for daily build/daily/)")
    pub.add_argument("--min-app-build", type=int, default=DEFAULT_MIN_APP_BUILD,
                     help=f"oldest CFBundleVersion that may apply the packs (default {DEFAULT_MIN_APP_BUILD})")
    pub.add_argument("--credentials", help="service-account key JSON (else $GOOGLE_APPLICATION_CREDENTIALS)")
    pub.add_argument("--bucket", help="Storage bucket (else $WORDFINDER_STORAGE_BUCKET, else <project_id>.firebasestorage.app)")
    pub.add_argument("--force", action="store_true",
                     help="re-upload even if this version is already published or a pack path holds other bytes; "
                          "daily: overwrite a published day whose words differ")
    day = parser.add_argument_group("daily")
    day.add_argument("--from", dest="date_from", help="first day, YYYY-MM-DD (default today UTC)")
    day.add_argument("--days", type=int, default=DAILY_DEFAULT_DAYS,
                     help=f"number of days (default {DAILY_DEFAULT_DAYS})")
    return parser


def main() -> int:
    args = make_parser().parse_args()
    if args.command == "check":
        errors, warnings = check(args.baseline or None)
        return 0 if report(errors, warnings) else 1
    return {"build": build, "verify": verify, "stats": print_stats, "publish": publish,
            "daily": daily}[args.command](args)


if __name__ == "__main__":
    sys.exit(main())
