#!/usr/bin/env bash
# Plans without checkpoints must behave exactly as before checkpoint waves (v0.8.0).
# golden/unchanged.txt was written by plan-state as it stood on master at 08b8f7c, before
# any wave code existed. For every plan it names, this test runs check, ready, tree,
# render and a set on today's plan-state and compares the output byte for byte. render and
# set are recorded as the diff they make, so editing a plan's prose does not move the file.
#
#   bash tests/plan-state/unchanged.test.sh            compare
#   PLAN_STATE=<file> bash tests/plan-state/unchanged.test.sh --write
#        rewrite the golden file with a plan-state you trust, such as 0.7.0's:
#        git show 08b8f7c:skills/writing-dag-plans/plan-state > /tmp/ps070
#        The point of the file is that it does not move: regenerate it only with that
#        script, after a plan named in it was edited.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="${PLAN_STATE:-$REPO/skills/writing-dag-plans/plan-state}"
GOLD="$REPO/tests/plan-state/golden/unchanged.txt"
command -v rg >/dev/null 2>&1 || { echo "tests need rg (ripgrep)" >&2; exit 2; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
cd "$REPO" || exit 2

# One block per plan. render and set run on a copy, so the plan in the repo is never touched.
snapshot() {
  f="$1"
  echo "=== $f"
  out="$(sh "$SCRIPT" check "$f" 2>&1)"; echo "--- check rc=$?"; printf '%s\n' "$out"
  out="$(sh "$SCRIPT" ready "$f" 2>&1)"; echo "--- ready rc=$?"; printf '%s\n' "$out"
  out="$(sh "$SCRIPT" tree "$f" 2>&1)"; echo "--- tree rc=$?"; printf '%s\n' "$out"
  cp "$f" "$tmp/p.md"
  out="$(sh "$SCRIPT" render "$tmp/p.md" 2>&1)"; rc=$?
  echo "--- render rc=$rc"; printf '%s\n' "$out"; diff "$f" "$tmp/p.md"
  id="$(sh "$SCRIPT" ready "$tmp/p.md" 2>/dev/null | head -n 1)"
  if [ -n "$id" ]; then
    cp "$tmp/p.md" "$tmp/q.md"
    out="$(sh "$SCRIPT" set "$tmp/p.md" "$id" ready 2>&1)"; rc=$?
    echo "--- set $id ready rc=$rc"; printf '%s\n' "$out"; diff "$tmp/q.md" "$tmp/p.md"
  fi
}

if [ "${1:-}" = "--write" ]; then
  mkdir -p "$(dirname "$GOLD")"
  git ls-files '*.md' | while IFS= read -r f; do
    rg -q '^## Task:' "$f" && snapshot "$f"
  done > "$GOLD"
  echo "wrote $(rg -c '^=== ' "$GOLD") plans to $GOLD"
  exit 0
fi

[ -r "$GOLD" ] || { echo "FAIL: no golden file at $GOLD"; exit 1; }
passes=0; fails=0
files="$(sed -n 's/^=== //p' "$GOLD")"
[ -n "$files" ] || { echo "FAIL: golden file names no plans"; exit 1; }
while IFS= read -r f; do
  awk -v F="=== $f" '$0 == F { on = 1; print; next } on && /^=== / { exit } on { print }' "$GOLD" > "$tmp/want"
  snapshot "$f" > "$tmp/got"
  if cmp -s "$tmp/want" "$tmp/got"; then passes=$((passes+1)); echo "  PASS: $f unchanged"
  else fails=$((fails+1)); echo "  FAIL: $f changed"; diff "$tmp/want" "$tmp/got" | head -n 20; fi
done <<EOF
$files
EOF
echo "RESULT: $passes passed, $fails failed"
[ "$fails" -eq 0 ]
