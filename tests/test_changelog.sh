#!/usr/bin/env bash
# Changelog fragments (wb-pql): each pull request adds changes/<date>-<slug>.md instead of
# editing CHANGELOG.md, so parallel pull requests never conflict; scripts/release folds them in.
source "$(dirname "$0")/lib.sh"
T="$(newtmp)"; trap 'rm -rf "$T"' EXIT
REL="$REPO/scripts/release"

mk() {  # a release tree: VERSION 0.1, one released section, two fragments and the README
  rm -rf "$T/r"; mkdir -p "$T/r/changes"
  printf '0.1\n' > "$T/r/VERSION"
  printf '# Changelog\n\nWhat changed.\n\n## 0.1 — 2026-11-17\n\n- First release.\n' > "$T/r/CHANGELOG.md"
  printf -- '- An older thing.\n' > "$T/r/changes/2026-12-01-older.md"
  printf -- '- A newer thing,\n  over two lines.\n' > "$T/r/changes/2026-12-03-newer.md"
  printf '# changes\n' > "$T/r/changes/README.md"
}

mk
out=$(WB_TODAY=2026-12-06 "$REL" 0.2 "$T/r" 2>&1); rc=$?
assert_eq "release: exit 0" "$rc" "0"
assert_eq "release: VERSION bumped" "$(cat "$T/r/VERSION")" "0.2"
c=$(cat "$T/r/CHANGELOG.md")
assert_contains "release: a dated section for the version" "$c" "## 0.2 — 2026-12-06"
assert_contains "release: the intro is kept" "$c" "# Changelog

What changed.

## 0.2"
assert_contains "release: newest fragment first, multi-line kept, then the older one" "$c" "## 0.2 — 2026-12-06

- A newer thing,
  over two lines.

- An older thing.

## 0.1 — 2026-11-17"
assert_eq "release: fragments removed" "$(ls "$T/r/changes")" "README.md"
assert_contains "release: says what to do next" "$out" "git tag v0.2"

mk; out=$("$REL" 0.1 "$T/r" 2>&1); rc=$?
assert_eq "not newer than VERSION: refused" "$rc" "1"
assert_eq "refused: nothing changed" "$(cat "$T/r/VERSION")" "0.1"
mk; out=$("$REL" 0.2.1 "$T/r" 2>&1); rc=$?
assert_eq "not X.Y: refused" "$rc" "1"
mk; rm "$T/r/changes/"2026-*; out=$("$REL" 0.2 "$T/r" 2>&1); rc=$?
assert_eq "no fragments: refused" "$rc" "1"
assert_contains "and says why" "$out" "no changes/"

# the repo itself uses fragments
assert_not_contains "CHANGELOG.md has no Unreleased section: add a changes/ fragment instead" \
  "$(cat "$REPO/CHANGELOG.md")" "## Unreleased"
for f in "$REPO"/changes/*.md; do
  [ -e "$f" ] || continue
  [ "$(basename "$f")" = README.md ] && continue
  n=$(basename "$f")
  assert_contains "fragment $n is named <date>-<slug>.md" "$(printf '%s' "$n" | grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}-[a-z0-9-]+\.md$')" "$n"
  assert_eq "fragment $n starts with a bullet" "$(head -c 2 "$f")" "- "
done
finish
