# wordgen

Checks the word content in `Content/`, builds the bundled `Words.db`, and publishes remote word packs.
Not shipped with the app. The full reference is the docstring at the top of `wordgen.py`.

## No setup needed

`check`, `build`, `verify` and `stats` use the Python standard library only (system `python3`, 3.9 or later):

```bash
python3 Tools/wordgen/wordgen.py check
python3 Tools/wordgen/wordgen.py build      # Words.db, Content/manifest.json, WordFinder/Resources/ContentVersion.json
python3 Tools/wordgen/wordgen.py verify
python3 Tools/wordgen/wordgen.py stats
python3 Tools/wordgen/wordgen.py publish --dry-run   # writes the packs to build/publish/, uploads nothing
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

## Tests

```bash
python3 -m unittest discover -s Tools/wordgen -p 'test_*.py'
```

They work on a temp copy of `Content/` and a fake uploader; no network, no venv.
