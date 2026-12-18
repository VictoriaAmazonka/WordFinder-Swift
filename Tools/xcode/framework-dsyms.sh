#!/bin/bash
# Archive-only build phase: generates dSYMs for prebuilt frameworks embedded in the app that ship without one
# (Firebase Analytics/Firestore, Google Mobile Ads, UMP, gRPC, abseil...). App Store Connect otherwise reports
# "Upload Symbols Failed" for each. The binaries are stripped, so the dSYMs carry only the matching UUIDs:
# enough to silence the warning, not to symbolicate Google's own code.
set -euo pipefail

[ "${DEBUG_INFORMATION_FORMAT:-}" = "dwarf-with-dsym" ] || exit 0

frameworks_dir="${TARGET_BUILD_DIR}/${FRAMEWORKS_FOLDER_PATH}"
[ -d "$frameworks_dir" ] || exit 0
mkdir -p "${DWARF_DSYM_FOLDER_PATH}"

for framework in "$frameworks_dir"/*.framework; do
    [ -d "$framework" ] || continue
    name="$(basename "$framework" .framework)"
    binary="$framework/$name"
    dsym="${DWARF_DSYM_FOLDER_PATH}/$name.framework.dSYM"
    [ -f "$binary" ] || continue
    [ -d "$dsym" ] && continue   # a real dSYM (e.g. from a source package) wins
    echo "Generating $name.framework.dSYM"
    xcrun dsymutil "$binary" -o "$dsym" 2>&1 | grep -v "no debug symbols in executable" || true
done
