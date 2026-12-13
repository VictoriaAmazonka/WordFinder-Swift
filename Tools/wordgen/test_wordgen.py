"""Tests for wordgen build/verify (ContentVersion.json) and publish (Phase 4 remote packs).

    python3 -m unittest discover -s Tools/wordgen -p 'test_*.py'

Standard library only. Every test works on a copy of Content/ in a temp folder; the repo is never modified.
"""
from __future__ import annotations

import contextlib
import csv
import hashlib
import io
import json
import os
import shutil
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wordgen  # noqa: E402

REPO_CONTENT = os.path.join(wordgen.ROOT, "Content")


class FakeUploader:
    """Records calls in order; `remote` is the Firestore manifest, `blobs` the Storage objects."""

    def __init__(self, remote=None, blobs=None):
        self.remote = remote
        self.blobs = dict(blobs or {})
        self.calls = []

    def read_manifest(self):
        self.calls.append(("read_manifest",))
        return self.remote

    def existing_pack(self, path):
        self.calls.append(("existing_pack", path))
        return self.blobs.get(path)

    def upload_pack(self, path, data):
        self.calls.append(("upload_pack", path))
        self.blobs[path] = data

    def write_manifest(self, doc):
        self.calls.append(("write_manifest",))
        self.remote = doc


class WordgenTestCase(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="wordgen-test-")
        self.content = os.path.join(self.tmp, "Content")
        shutil.copytree(REPO_CONTENT, self.content)
        self.out = os.path.join(self.tmp, "out")
        patches = {
            "CONTENT": self.content,
            "MANIFEST": os.path.join(self.content, "manifest.json"),
            "DB_PATH": os.path.join(self.tmp, "Words.db"),
            "CONTENT_VERSION": os.path.join(self.tmp, "ContentVersion.json"),
            "PUBLISH_OUT": self.out,
        }
        self._saved = {k: getattr(wordgen, k) for k in patches}
        for k, v in patches.items():
            setattr(wordgen, k, v)
        self.version = self.manifest()["version"]
        self.today = None

    def tearDown(self):
        for k, v in self._saved.items():
            setattr(wordgen, k, v)
        shutil.rmtree(self.tmp, ignore_errors=True)

    def manifest(self):
        with open(wordgen.MANIFEST, encoding="utf-8") as f:
            return json.load(f)

    def run_cmd(self, *argv, uploader_factory=None):
        args = wordgen.make_parser().parse_args(list(argv) + ["--baseline", ""])
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            if args.command == "publish":
                code = wordgen.publish(args, uploader_factory=uploader_factory)
            elif args.command == "daily":
                code = wordgen.daily(args, uploader_factory=uploader_factory, today=self.today)
            else:
                code = {"build": wordgen.build, "verify": wordgen.verify}[args.command](args)
        return code, buf.getvalue()

    def csv_rows(self, name):
        with open(os.path.join(self.content, name), encoding="utf-8", newline="") as f:
            return list(csv.DictReader(f))


class BuildVersionTests(WordgenTestCase):
    def test_build_writes_content_version_without_bump(self):
        code, out = self.run_cmd("build")
        self.assertEqual(code, 0, out)
        self.assertEqual(self.manifest()["version"], self.version)
        with open(wordgen.CONTENT_VERSION, encoding="utf-8") as f:
            self.assertEqual(f.read(), json.dumps({"version": self.version}, indent=2) + "\n")
        code, out = self.run_cmd("verify")
        self.assertEqual(code, 0, out)

    def test_verify_fails_on_missing_or_wrong_content_version(self):
        self.assertEqual(self.run_cmd("build")[0], 0)
        os.remove(wordgen.CONTENT_VERSION)
        code, out = self.run_cmd("verify")
        self.assertEqual(code, 1)
        self.assertIn("run `wordgen build`", out)
        with open(wordgen.CONTENT_VERSION, "w", encoding="utf-8") as f:
            f.write(json.dumps({"version": self.version + 1}, indent=2) + "\n")
        code, out = self.run_cmd("verify")
        self.assertEqual(code, 1)
        self.assertIn("ContentVersion.json", out)


class DryRunTests(WordgenTestCase):
    def test_dry_run_packs_match_contract(self):
        code, out = self.run_cmd("publish", "--dry-run", "--out", self.out)
        self.assertEqual(code, 0, out)
        with open(os.path.join(self.out, "manifest.json"), encoding="utf-8") as f:
            doc = json.load(f)
        self.assertEqual(doc["format"], 1)
        self.assertEqual(doc["version"], self.version)
        self.assertEqual(doc["minAppBuild"], 20000)
        self.assertRegex(doc["publishedAt"], r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$")
        self.assertEqual([p["lang"] for p in doc["packs"]], ["en", "uk"])
        categories = self.csv_rows("categories.csv")
        corrections = self.csv_rows("corrections.csv")
        for entry in doc["packs"]:
            lang = entry["lang"]
            self.assertEqual(entry["path"], f"content/{lang}/v{self.version}.json")
            path = os.path.join(self.out, "content", lang, f"v{self.version}.json")
            with open(path, "rb") as f:
                data = f.read()
            self.assertEqual(entry["sha256"], hashlib.sha256(data).hexdigest())
            self.assertEqual(entry["bytes"], len(data))
            pack = json.loads(data.decode("utf-8"))
            # compact, non-ASCII kept as UTF-8
            self.assertEqual(data, json.dumps(pack, ensure_ascii=False, separators=(",", ":")).encode("utf-8"))
            self.assertEqual(list(pack), ["format", "lang", "version", "categories", "corrections", "words"])
            self.assertEqual((pack["format"], pack["lang"], pack["version"]), (1, lang, self.version))
            self.assertEqual(len(pack["categories"]), len(categories))
            self.assertEqual(set(pack["categories"][0]), {"id", "name_en", "name_uk", "is_free"})
            self.assertIsInstance(pack["categories"][0]["is_free"], int)
            self.assertEqual([c["id"] for c in pack["corrections"]],
                             sorted(int(r["id"]) for r in corrections if r["lang"] == lang))
            if lang == "uk":
                self.assertIn({"id": 274, "old_word": "Хідгник", "new_word": "хідник"}, pack["corrections"])
            rows = self.csv_rows(f"{lang}.csv")
            words = pack["words"]
            self.assertEqual(len(words), len(rows))  # full pack: retired rows included
            ids = [w["id"] for w in words]
            self.assertEqual(ids, sorted(ids))
            live = [w for w in words if not w["retired"]]
            self.assertLess(len(live), len(words))
            self.assertEqual(entry["count"], len(live))
            self.assertEqual(entry["count"], self.manifest()["languages"][lang]["count"])
            w = words[0]
            self.assertEqual(list(w), ["id", "word", "clue", "easier_clue", "translation", "category",
                                       "complexity", "is_pro", "is_daily", "added_in", "retired"])
            for k in ("id", "category", "is_pro", "is_daily", "added_in"):
                self.assertIsInstance(w[k], int, k)
            for k in ("word", "clue", "easier_clue", "translation", "complexity", "retired"):
                self.assertIsInstance(w[k], str, k)
                self.assertEqual(w[k], w[k].strip())
        self.assertIn("dry run", out)

    def test_dry_run_is_deterministic(self):
        a = wordgen.build_packs(self.version)
        b = wordgen.build_packs(self.version)
        self.assertEqual([p["sha256"] for p in a], [p["sha256"] for p in b])

    def test_stale_manifest_refuses(self):
        rows = wordgen.load_words("en")
        next(r for r in rows if r["is_daily"] == "1")["is_daily"] = "0"
        wordgen.write_words("en", rows)
        code, out = self.run_cmd("publish", "--dry-run", "--out", self.out)
        self.assertEqual(code, 1, out)
        self.assertIn("stale", out)
        self.assertIn("wordgen.py build", out)
        self.assertFalse(os.path.exists(self.out))


class PublishTests(WordgenTestCase):
    def setUp(self):
        super().setUp()
        self.key = os.path.join(self.tmp, "key.json")
        with open(self.key, "w", encoding="utf-8") as f:
            json.dump({"project_id": "demo-wordfinder"}, f)
        self.fake = FakeUploader()
        self.seen = {}

    def factory(self, credentials, bucket):
        self.seen = {"credentials": credentials, "bucket": bucket}
        return self.fake

    def publish(self, *extra):
        return self.run_cmd("publish", "--out", self.out, "--credentials", self.key, *extra,
                            uploader_factory=self.factory)

    def test_uploads_packs_before_manifest(self):
        code, out = self.publish()
        self.assertEqual(code, 0, out)
        self.assertEqual(self.seen["bucket"], "demo-wordfinder.firebasestorage.app")
        names = [c[0] for c in self.fake.calls]
        self.assertEqual(names[0], "read_manifest")
        self.assertEqual(names[-1], "write_manifest")
        uploads = [c[1] for c in self.fake.calls if c[0] == "upload_pack"]
        self.assertEqual(uploads, [f"content/en/v{self.version}.json", f"content/uk/v{self.version}.json"])
        self.assertLess(max(i for i, n in enumerate(names) if n == "upload_pack"), names.index("write_manifest"))
        for p in self.fake.remote["packs"]:
            self.assertEqual(hashlib.sha256(self.fake.blobs[p["path"]]).hexdigest(), p["sha256"])
            with open(os.path.join(self.out, *p["path"].split("/")), "rb") as f:
                self.assertEqual(f.read(), self.fake.blobs[p["path"]])  # dry-run output written too
        self.assertEqual(self.fake.remote["version"], self.version)

    def test_same_version_same_packs_is_already_published(self):
        self.assertEqual(self.publish()[0], 0)
        self.fake.calls.clear()
        code, out = self.publish()
        self.assertEqual(code, 0)
        self.assertIn("already published", out)
        self.assertNotIn("upload_pack", [c[0] for c in self.fake.calls])
        self.assertNotIn("write_manifest", [c[0] for c in self.fake.calls])

    def test_refuses_newer_remote_version(self):
        self.fake.remote = {"version": self.version + 1, "packs": []}
        code, out = self.publish("--force")
        self.assertEqual(code, 1)
        self.assertIn("newer than local", out)
        self.assertEqual([c[0] for c in self.fake.calls], ["read_manifest"])

    def test_refuses_equal_version_with_other_packs(self):
        self.fake.remote = {"version": self.version, "packs": [{"lang": "en", "sha256": "0" * 64}]}
        code, out = self.publish()
        self.assertEqual(code, 1)
        self.assertIn("already published with different packs", out)
        self.assertEqual([c[0] for c in self.fake.calls], ["read_manifest"])

    def test_refuses_existing_pack_with_other_bytes(self):
        path = f"content/uk/v{self.version}.json"
        self.fake.blobs[path] = b"{}"
        code, out = self.publish()
        self.assertEqual(code, 1)
        self.assertIn("different bytes", out)
        self.assertNotIn("upload_pack", [c[0] for c in self.fake.calls])
        self.assertIsNone(self.fake.remote)
        code, out = self.publish("--force")
        self.assertEqual(code, 0, out)
        self.assertNotEqual(self.fake.blobs[path], b"{}")

    def test_older_remote_version_is_upgraded(self):
        self.fake.remote = {"version": self.version - 1, "packs": []}
        self.assertEqual(self.publish()[0], 0)
        self.assertEqual(self.fake.remote["version"], self.version)

    def test_bucket_flag_and_env(self):
        self.assertEqual(self.publish("--bucket", "custom-bucket")[0], 0)
        self.assertEqual(self.seen["bucket"], "custom-bucket")

    def test_missing_credentials(self):
        saved = os.environ.pop("GOOGLE_APPLICATION_CREDENTIALS", None)
        try:
            code, out = self.run_cmd("publish", "--out", self.out, uploader_factory=self.factory)
        finally:
            if saved is not None:
                os.environ["GOOGLE_APPLICATION_CREDENTIALS"] = saved
        self.assertEqual(code, 1)
        self.assertIn("--credentials", out)
        self.assertIn("GOOGLE_APPLICATION_CREDENTIALS", out)
        self.assertEqual(self.fake.calls, [])

    def test_min_app_build_flag(self):
        self.assertEqual(self.publish("--min-app-build", "20105")[0], 0)
        self.assertEqual(self.fake.remote["minAppBuild"], 20105)


class FakeDailyWriter:
    def __init__(self, docs=None):
        self.docs = dict(docs or {})
        self.calls = []

    def read_daily(self, n):
        self.calls.append(("read_daily", n))
        return self.docs.get(n)

    def write_daily(self, n, doc):
        self.calls.append(("write_daily", n))
        self.docs[n] = dict(doc, publishedAt="server")


class DailyPickTests(WordgenTestCase):
    def test_splitmix64_reference(self):
        rng = wordgen.SplitMix64(0)
        self.assertEqual([rng.next() for _ in range(3)],
                         [0xE220A8397B1DCDAF, 0x6E789E6AA1B965F4, 0x06C45D188009454F])

    def test_day_number(self):
        self.assertEqual(wordgen.day_number("2026-12-01"), 1)
        self.assertEqual(wordgen.day_number("2026-12-31"), 31)
        self.assertEqual(wordgen.day_number("2027-01-01"), 32)
        self.assertEqual(wordgen.day_number("2026-11-30"), 0)
        self.assertEqual(wordgen.day_date(32), "2027-01-01")

    def test_pool_follows_the_rule(self):
        for lang in wordgen.LANGS:
            rows = wordgen.load_words(lang)
            pool = wordgen.daily_pool(lang)
            self.assertEqual(pool, sorted(int(r["id"]) for r in rows if wordgen.fits_daily(r)))
            self.assertGreaterEqual(len(pool), wordgen.MIN_DAILY_POOL)

    def test_pick_is_deterministic_and_matches_contract(self):
        pool = [10, 20, 30, 40, 50, 60, 70]
        order = wordgen.daily_order("en", pool)
        self.assertEqual(order, wordgen.daily_order("en", pool))
        self.assertNotEqual(order, wordgen.daily_order("uk", pool))
        self.assertEqual(sorted(order), pool)
        # contract: Fisher-Yates from the end, j = next() % (i + 1)
        expect, rng = list(pool), wordgen.SplitMix64(0x5EEDDA1100000000)
        for i in range(len(expect) - 1, 0, -1):
            j = rng.next() % (i + 1)
            expect[i], expect[j] = expect[j], expect[i]
        self.assertEqual(order, expect)
        self.assertEqual(wordgen.daily_ids(order, 1), order[0:5])
        self.assertEqual(wordgen.daily_ids(order, 2), order[5:7] + order[0:3])  # wraps
        self.assertEqual(wordgen.daily_seed(1), wordgen.SplitMix64(1).next() >> 32)
        self.assertLess(wordgen.daily_seed(1), 2 ** 32)

    def test_real_pool_days_are_distinct_within_a_cycle(self):
        orders = wordgen.daily_orders()
        for lang, order in orders.items():
            days = [wordgen.daily_ids(order, n) for n in range(1, len(order) // 5 + 1)]
            flat = [i for d in days for i in d]
            self.assertEqual(len(flat), len(set(flat)), lang)


class DailyCommandTests(WordgenTestCase):
    def setUp(self):
        super().setUp()
        self.today = "2026-12-13"
        self.key = os.path.join(self.tmp, "key.json")
        with open(self.key, "w", encoding="utf-8") as f:
            json.dump({"project_id": "demo-wordfinder"}, f)
        self.fake = FakeDailyWriter()
        self.seen = None

    def factory(self, credentials):
        self.seen = credentials
        return self.fake

    def daily(self, *extra):
        return self.run_cmd("daily", "--out", self.out, *extra, uploader_factory=self.factory)

    def read_out(self, n):
        with open(os.path.join(self.out, "daily", f"{n}.json"), encoding="utf-8") as f:
            return json.load(f)

    def test_dry_run_writes_docs_and_uploads_nothing(self):
        code, out = self.daily("--dry-run")
        self.assertEqual(code, 0, out)
        self.assertIn("dry run", out)
        self.assertIsNone(self.seen)
        orders = wordgen.daily_orders()
        files = sorted(os.listdir(os.path.join(self.out, "daily")), key=lambda n: int(n.split(".")[0]))
        self.assertEqual(files, [f"{n}.json" for n in range(13, 27)])  # 14 days from today
        doc = self.read_out(13)
        self.assertEqual(list(doc), ["number", "date", "seed", "grid", "words", "contentVersion"])
        self.assertEqual(doc["date"], "2026-12-13")
        self.assertEqual(doc["grid"], 5)
        self.assertEqual(doc["contentVersion"], self.version)
        self.assertEqual(doc["seed"], wordgen.daily_seed(13))
        self.assertEqual(doc["words"], {lang: wordgen.daily_ids(orders[lang], 13) for lang in ("en", "uk")})

    def test_from_and_days(self):
        code, out = self.daily("--dry-run", "--from", "2026-12-20", "--days", "3")
        self.assertEqual(code, 0, out)
        self.assertEqual(sorted(os.listdir(os.path.join(self.out, "daily"))), ["20.json", "21.json", "22.json"])

    def test_never_publishes_past_days(self):
        code, out = self.daily("--credentials", self.key, "--from", "2026-12-12")
        self.assertEqual(code, 1)
        self.assertIn("past days are never published", out)
        self.assertEqual(self.fake.calls, [])
        code, out = self.daily("--credentials", self.key, "--from", "2026-11-30", "--dry-run")
        self.assertEqual(code, 1)
        self.assertIn("before day 1", out)

    def test_publish_writes_every_day(self):
        code, out = self.daily("--credentials", self.key, "--days", "3")
        self.assertEqual(code, 0, out)
        self.assertEqual(self.seen, self.key)
        self.assertEqual(sorted(self.fake.docs), [13, 14, 15])
        self.assertEqual([c[0] for c in self.fake.calls[:3]], ["read_daily"] * 3)  # all reads before any write
        self.assertEqual(self.fake.docs[14]["words"], self.read_out(14)["words"])

    def test_identical_days_are_skipped(self):
        self.assertEqual(self.daily("--credentials", self.key, "--days", "2")[0], 0)
        self.fake.calls.clear()
        code, out = self.daily("--credentials", self.key, "--days", "3")
        self.assertEqual(code, 0, out)
        self.assertEqual([c for c in self.fake.calls if c[0] == "write_daily"], [("write_daily", 15)])
        self.assertIn("already published", out)

    def test_conflicting_day_is_an_error_without_force(self):
        other = dict(self.fake_doc(14), words={"en": [1, 2, 3, 4, 5], "uk": [1, 2, 3, 4, 5]})
        self.fake.docs[14] = other
        code, out = self.daily("--credentials", self.key, "--days", "3")
        self.assertEqual(code, 1)
        self.assertIn("daily/14", out)
        self.assertNotIn("write_daily", [c[0] for c in self.fake.calls])  # nothing written
        code, out = self.daily("--credentials", self.key, "--days", "3", "--force")
        self.assertEqual(code, 0, out)
        self.assertNotEqual(self.fake.docs[14]["words"], other["words"])

    def test_missing_credentials(self):
        saved = os.environ.pop("GOOGLE_APPLICATION_CREDENTIALS", None)
        try:
            code, out = self.daily()
        finally:
            if saved is not None:
                os.environ["GOOGLE_APPLICATION_CREDENTIALS"] = saved
        self.assertEqual(code, 1)
        self.assertIn("--credentials", out)
        self.assertIsNone(self.seen)

    def test_stale_manifest_refuses(self):
        rows = wordgen.load_words("en")
        rows[-1]["clue"] += " x"
        wordgen.write_words("en", rows)
        code, out = self.daily("--dry-run")
        self.assertEqual(code, 1)
        self.assertIn("stale", out)

    def fake_doc(self, n):
        return wordgen.daily_doc(n, wordgen.daily_orders(), self.version)


class DailyCheckTests(WordgenTestCase):
    def test_daily_flag_must_fit_the_rule(self):
        rows = wordgen.load_words("en")
        hard = next(r for r in rows if r["complexity"] == "hard" and not r["retired"].strip())
        hard["is_daily"] = "1"
        wordgen.write_words("en", rows)
        errors, _ = wordgen.check(None, quiet=True)
        self.assertTrue(any(f"id {hard['id']}" in e and "is_daily" in e for e in errors), errors)

    def test_pool_minimum(self):
        rows = wordgen.load_words("uk")
        for r in rows[: len(rows) - 100]:
            r["is_daily"] = "0"
        wordgen.write_words("uk", rows)
        errors, _ = wordgen.check(None, quiet=True)
        self.assertTrue(any("daily pool" in e for e in errors), errors)


if __name__ == "__main__":
    unittest.main()
