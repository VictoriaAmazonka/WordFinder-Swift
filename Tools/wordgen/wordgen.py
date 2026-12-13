#!/usr/bin/env python3
"""wordgen: checks the word content in Content/ and builds the bundled Words.db from it.

Not shipped with the app. Python 3 standard library only.

    python3 Tools/wordgen/wordgen.py check            # validate Content/*.csv (exit 1 on errors)
    python3 Tools/wordgen/wordgen.py build            # check, then write Words.db + Content/manifest.json
    python3 Tools/wordgen/wordgen.py verify           # CI: Words.db and manifest match the CSVs
    python3 Tools/wordgen/wordgen.py stats            # counts per language, category and difficulty

Content/{en,uk}.csv columns:
    id, word, clue, easier_clue, translation, category, complexity, is_pro, is_daily, added_in, retired
  - id:          stable forever. 1-683 are the 1.x words; new words use 1001 and up. Never renumber or reuse.
  - category:    id from Content/categories.csv (shared by both languages).
  - complexity:  easy | medium | hard.
  - is_pro:      0 = free word, 1 = Premium.
  - is_daily:    1 = reserved for the Daily Challenge pool (Phase 7).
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
LETTER_COUNT = re.compile(r"\d+\s*(letter|літер|букв)", re.IGNORECASE)
CLUE_TOKENS = re.compile(r"[\w'’ʼ-]+")


# ---------------------------------------------------------------- loading

def read_csv_text(text: str) -> list[dict]:
    reader = csv.DictReader(io.StringIO(text))
    return [dict(row) for row in reader]


def load_categories(path=os.path.join(CONTENT, "categories.csv")) -> list[dict]:
    with open(path, encoding="utf-8", newline="") as f:
        rows = list(csv.DictReader(f))
    for r in rows:
        r["id"] = int(r["id"])
        r["is_free"] = int(r["is_free"] or 0)
    return rows


def load_words(lang: str, folder=CONTENT) -> list[dict]:
    with open(os.path.join(folder, LANGS[lang][0]), encoding="utf-8", newline="") as f:
        return read_csv_text(f.read())


def write_words(lang: str, rows: list[dict], folder=CONTENT) -> None:
    rows = sorted(rows, key=lambda r: int(r["id"]))
    with open(os.path.join(folder, LANGS[lang][0]), "w", encoding="utf-8", newline="") as f:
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

    for lang, (_, _, alphabet) in LANGS.items():
        rows = load_words(lang)
        where = f"{lang}.csv"
        seen_ids: set[int] = set()
        seen_words: dict[str, int] = {}
        per_category = collections.Counter()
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
    "Name" TEXT NULL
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
        con.executemany(f"INSERT INTO GameWordCategories{s} (Id, Name) VALUES (?, ?)",
                        [(c["id"], c["name_" + lang]) for c in sorted(categories, key=lambda c: c["id"])])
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
        out[f"categories{s}"] = con.execute(f"SELECT Id, Name FROM GameWordCategories{s} ORDER BY Id").fetchall()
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
    print(f"wrote {os.path.relpath(DB_PATH, ROOT)} and Content/manifest.json (content version {version})")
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


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=["check", "build", "verify", "stats"])
    parser.add_argument("--baseline", default="HEAD",
                        help="git ref whose Content/*.csv (or Words.db) the ids are checked against; '' to skip")
    args = parser.parse_args()
    if args.command == "check":
        errors, warnings = check(args.baseline or None)
        return 0 if report(errors, warnings) else 1
    return {"build": build, "verify": verify, "stats": print_stats}[args.command](args)


if __name__ == "__main__":
    sys.exit(main())
