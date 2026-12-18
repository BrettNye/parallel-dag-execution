#!/usr/bin/env bash
# A dry run of docs/examples/two-wave-plan.md in a scratch repository: the executor's
# bookkeeping without subagents. Each task's work is a commit to its declared files.
# The run is killed right after wave 1's cut commit, before the wave branch exists; the
# resume finds that cut, makes the branch there, and never cuts twice.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
PS="$REPO/skills/writing-dag-plans/plan-state"
WC="$REPO/skills/executing-dag-plans/wave-cut"
SAFE="$REPO/skills/executing-dag-plans/git-commit-safe"
EX="$REPO/docs/examples/two-wave-plan.md"
command -v rg >/dev/null 2>&1 || { echo "tests need rg (ripgrep)" >&2; exit 2; }
fails=0; passes=0
ok()   { passes=$((passes+1)); echo "  PASS: $1"; }
bad()  { fails=$((fails+1));  echo "  FAIL: $1"; }
chk()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected [$3] got [$2])"; fi; }
has()  { if printf '%s\n' "$2" | grep -qF -- "$3"; then ok "$1"; else bad "$1 (missing [$3] in: $2)"; fi; }

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_NOSYSTEM=1 HOME="$tmp/home"; mkdir -p "$HOME"
ps() { sh "$PS" "$@"; }
say() { echo "dry run: $*"; }

R="$tmp/repo"; P="$R/docs/plans/csv-export.md"
mkdir -p "$R/docs/plans"; git -C "$R" init -q -b main
echo "report tool" > "$R/README.md"; git -C "$R" add . && git -C "$R" commit -q -m init
git -C "$R" switch -q -c feat/csv-export
cp "$EX" "$P"
chk "the example plan validates" "$(ps check "$P")" ""
git -C "$R" add docs && git -C "$R" commit -q -m "docs: csv-export plan"

# One task's work: commit every file it declares, as git-commit-safe would for an implementer.
build() {
  ps waveinfo "$P" "$1" >/dev/null 2>&1 && kind=gate || kind=task
  files=$(awk -v id="$1" '$0 == "id: " id { t = 1 } t && /^files:/ { sub(/^files: *\[/, ""); sub(/\].*$/, ""); gsub(/, */, " "); print; exit }' "$P")
  for f in $files; do mkdir -p "$(dirname "$R/$f")"; echo "$1" >> "$R/$f"; done
  ( cd "$R" && sh "$SAFE" "feat: $1" $files ) >/dev/null || bad "commit for $1"
}
# One tick: dispatch every ready task, finish it, and record it. A checkpoint is finished by wave-cut.
tick() {
  ids=$(ps ready "$P"); [ -n "$ids" ] || return 1
  for id in $ids; do
    ps set "$P" "$id" ready >/dev/null; ps set "$P" "$id" running >/dev/null
    build "$id"
    if ps waveinfo "$P" "$id" 2>/dev/null | grep -qx 'kind checkpoint'; then
      if [ "${CRASH_AT:-}" = "$id" ]; then
        # wave-cut's first two steps, then the controller dies: the cut commit exists, no branch.
        ps set "$P" "$id" done >/dev/null
        ( cd "$R" && sh "$SAFE" "chore(plan): $id done, cut wave 1" docs/plans/csv-export.md ) >/dev/null
        CUT=$(git -C "$R" rev-parse HEAD)
        say "killed after the cut commit $(printf '%s' "$CUT" | cut -c1-7), before the branch"
        return 2
      fi
      out=$(sh "$WC" cut "$P" "$id"); rc=$?; say "$out"
      [ "$rc" -eq 0 ] || { bad "wave-cut cut $id exit $rc"; return 1; }
    else
      ps set "$P" "$id" done >/dev/null
    fi
  done
  return 0
}

say "wave 1"
CRASH_AT=gate-1
while tick; do :; done
chk "no wave branch before the resume" "$(git -C "$R" branch --list 'feat/csv-export-wave-*')" ""

say "resume"
CRASH_AT=
for id in $(awk '/^id: / { id = $2 } /^checkpoint: true/ { print id }' "$P"); do
  st=$(ps waveinfo "$P" "$id" | sed -n 's/^status //p'); cut=$(ps waveinfo "$P" "$id" | sed -n 's/^cut //p')
  if [ "$st" = done ] && [ "$cut" = - ]; then out=$(sh "$WC" cut "$P" "$id"); say "$out"; fi
done
chk "the resume made the branch at the earlier cut" "$(git -C "$R" rev-parse feat/csv-export-wave-1)" "$CUT"
chk "cut_sha records it" "$(ps waveinfo "$P" gate-1 | sed -n 's/^cut //p')" "$CUT"
n=$(git -C "$R" rev-list --count HEAD)
out=$(sh "$WC" cut "$P" gate-1); say "$out"
has "a second resume finds the cut" "$out" "already cut at $CUT"
chk "a second resume adds no commit" "$(git -C "$R" rev-list --count HEAD)" "$n"

say "wave 2"
while tick; do :; done
out=$(sh "$WC" check "$P" gate-final); rc=$?; say "$out"
chk "wave 2 is clean from the cut" "$rc" "0"
has "wave 2 counts from the cut" "$out" "since $(printf '%s' "$CUT" | cut -c1-7)"
chk "every task is done" "$(ps tree "$P" | head -n 1)" "DAG: 6 tasks · 6 done · 0 running · 0 failed · 0 skipped · 0 pending"
chk "one wave branch" "$(git -C "$R" branch --list 'feat/csv-export-wave-*' | wc -l | tr -d ' ')" "1"
chk "the wave branch holds wave 1 only" "$(git -C "$R" ls-tree -r --name-only feat/csv-export-wave-1 -- src | tr '\n' ' ')" "src/csv/escape.sh src/csv/row.sh "

echo "RESULT: $passes passed, $fails failed"
[ "$fails" -eq 0 ]
