#!/usr/bin/env sh
# git-commit-safe must commit deletions of the paths it is given, the way an
# implementer leaves them: removed with `git rm`, removed from the working tree
# only, or the old side of a `git mv`. It must still commit only those paths.
set -eu

HELPER="$(cd "$(dirname "$0")/../../skills/executing-dag-plans" && pwd)/git-commit-safe"
[ -f "$HELPER" ] || { echo "FAIL: helper not found at $HELPER" >&2; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q
git config user.email t@t.test
git config user.name tester
mkdir old
for f in gone-rm.txt gone-fs.txt old/moved.txt other.txt; do echo "$f" > "$f"; done
git add . && git commit -qm base

fail=0

git rm -q gone-rm.txt             # deletion staged; the path is in neither index nor tree
rm gone-fs.txt                    # deletion in the working tree only
mkdir new && git mv old/moved.txt new/moved.txt   # rename: old path gone, new path staged
echo changed > other.txt && git add other.txt     # an unrelated staged change: must not be bundled

if ! sh "$HELPER" "remove and move" gone-rm.txt gone-fs.txt old/moved.txt new/moved.txt > out.log 2>&1; then
  echo "FAIL: helper exited non-zero:" >&2
  cat out.log >&2
  fail=1
fi

changed="$(git show --no-renames --name-status --format= HEAD | sort | tr '\t' ' ' | tr '\n' ';')"
want="A new/moved.txt;D gone-fs.txt;D gone-rm.txt;D old/moved.txt;"
if [ "$changed" != "$want" ]; then
  echo "FAIL: HEAD changed [$changed], want [$want]" >&2
  fail=1
fi

if [ "$(git log --format=%s -1)" != "remove and move" ]; then
  echo "FAIL: HEAD is not the helper's commit" >&2
  fail=1
fi

# The unrelated staged change stays staged and out of the commit.
if [ "$(git diff --cached --name-only)" != "other.txt" ]; then
  echo "FAIL: other.txt should still be staged and uncommitted" >&2
  fail=1
fi

# A path that never existed is still an error, so a typo is not silently skipped.
if sh "$HELPER" "typo" no-such-file.txt > typo.log 2>&1; then
  echo "FAIL: a path that never existed should fail" >&2
  fail=1
fi

[ "$fail" -eq 0 ] && echo "PASS deleted-paths"
exit "$fail"
