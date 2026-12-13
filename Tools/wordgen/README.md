# wordgen

Checks the word content in `Content/`, builds the bundled `Words.db`, publishes remote word packs, and publishes
the Daily Challenge days (`daily/{n}`).
Not shipped with the app. The full reference is the docstring at the top of `wordgen.py`.

## No setup needed

`check`, `build`, `verify`, `stats` and the dry runs use the Python standard library only (system `python3`, 3.9 or later):

```bash
python3 Tools/wordgen/wordgen.py check
python3 Tools/wordgen/wordgen.py build      # Words.db, Content/manifest.json, WordFinder/Resources/ContentVersion.json
python3 Tools/wordgen/wordgen.py verify
python3 Tools/wordgen/wordgen.py stats
python3 Tools/wordgen/wordgen.py publish --dry-run   # writes the packs to build/publish/, uploads nothing
python3 Tools/wordgen/wordgen.py daily --dry-run     # writes 14 days of daily/{n} docs to build/daily/, uploads nothing
```

## Publishing (venv)

A real `publish` uploads to Firebase with the Admin SDK. Install it once in a venv (gitignored):

```bash
python3 -m venv Tools/wordgen/.venv && Tools/wordgen/.venv/bin/pip install -r Tools/wordgen/requirements.txt
Tools/wordgen/.venv/bin/python Tools/wordgen/wordgen.py publish --credentials ~/.config/wordfinder/firebase-admin.json
```

The service-account key stays outside the repo. Setup, workflow and rollback: `Docs/Firebase.md`,
section "Publishing words (Phase 4)".

Flags: `--dry-run`, `--out DIR` (default `build/publish/`), `--min-app-build N` (default 20000),
`--credentials PATH` (else `$GOOGLE_APPLICATION_CREDENTIALS`), `--bucket NAME` (else
`$WORDFINDER_STORAGE_BUCKET`, else `<project_id>.firebasestorage.app`), `--force`.

## Daily Challenge (Phase 7)

The daily pool is the live rows with `is_daily = 1`: only Premium, easy or medium, 4–8 letters (`check` reports any
other row with `is_daily = 1`, and a pool under 300 words per language). `daily` picks 5 ids per day and language with
the same SplitMix64 shuffle as the app's offline fallback and writes Firestore `daily/{n}` (n = 1 on 2026-12-01):

```bash
python3 Tools/wordgen/wordgen.py daily --dry-run [--from YYYY-MM-DD] [--days N] [--out DIR]
Tools/wordgen/.venv/bin/python Tools/wordgen/wordgen.py daily --credentials ~/.config/wordfinder/firebase-admin.json
```

Flags: `--from` (default today, UTC), `--days` (default 14), `--dry-run`, `--out DIR` (default `build/daily/`),
`--credentials`, `--force` (overwrite a published day whose words differ; without it that is an error and nothing is
written, while identical days are skipped). Days before today (UTC) are never published. Schedule and fallback:
`Docs/Firebase.md` → "Daily Challenge".

## Tests

```bash
python3 -m unittest discover -s Tools/wordgen -p 'test_*.py'
```

They work on a temp copy of `Content/` and a fake uploader / daily writer; no network, no venv.
