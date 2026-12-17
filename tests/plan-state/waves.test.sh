#!/usr/bin/env bash
# Checkpoint waves in plan-state: rule 18, the waves command, waveinfo, cut, and wave_base.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REPO/skills/writing-dag-plans/plan-state"
[ -f "$SCRIPT" ] || { echo "FAIL: plan-state not found at $SCRIPT" >&2; exit 1; }
command -v rg >/dev/null 2>&1 || { echo "tests need rg (ripgrep)" >&2; exit 2; }
if command -v dash >/dev/null 2>&1; then ALTSH=dash; else ALTSH=sh; echo "NOTE: dash not installed - alt-shell cases run under sh"; fi
fails=0; passes=0
ok()   { passes=$((passes+1)); echo "  PASS: $1"; }
bad()  { fails=$((fails+1));  echo "  FAIL: $1"; }
chk()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected [$3] got [$2])"; fi; }
has()  { if printf '%s\n' "$2" | grep -qF -- "$3"; then ok "$1"; else bad "$1 (missing [$3] in: $2)"; fi; }
hasnt(){ if printf '%s\n' "$2" | grep -qF -- "$3"; then bad "$1 (unexpected [$3] in: $2)"; else ok "$1"; fi; }

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
ps() { sh "$SCRIPT" "$@"; }

# Two waves as an author writes them: wave numbers and gate markers, no barrier edges yet.
# Wave 1: w1-a -> w1-b, ended by checkpoint cp-1. Wave 2: w2-c -> w2-d, ended by final gate gate.
two_wave() {
cat > "$1" <<'EOF'
---
title: two waves
created: 2026-12-17
target_branch: main
---

```mermaid
flowchart TD
    stale["stale"]
```

## Context

Demo.

## Tasks

## Task: parser

```yaml
id: w1-a
wave: 1
depends_on: []
files: [src/a.sh]
status: pending
```

## Task: parser cli

```yaml
id: w1-b
wave: 1
depends_on: [w1-a]
files: [src/b.sh]
status: pending
```

## Task: wave 1 gate

```yaml
id: cp-1
wave: 1
checkpoint: true
depends_on: []
files: [docs/gate-1.md]
status: pending
```

## Task: report

```yaml
id: w2-c
wave: 2
wave_reason: changes report output; reviewers want the parser merged first
depends_on:
  - w1-b
files: [src/c.sh]
status: pending
```

## Task: report docs

```yaml
id: w2-d
wave: 2
depends_on: [w2-c]
files: [docs/report.md]
status: pending
```

## Task: final gate

```yaml
id: gate
wave: 2
final_gate: true
depends_on: []
files: [docs/gate-2.md]
status: pending
```
EOF
}
# Set a yaml field on one task: setf <file> <id> <key> <value>; an empty value deletes the key.
# A missing key goes in just before the task's status line.
setf() { awk -v id="$2" -v k="$3" -v v="$4" '
  $0 == "id: " id { t = 1; print; next }
  t && index($0, k ":") == 1 { t = 0; if (v != "") print k ": " v; next }
  t && /^status:/ { if (v != "") print k ": " v; t = 0 }
  { print }' "$1" > "$1.t" && mv "$1.t" "$1"; }

echo "== waves writes the barrier edges"
two_wave "$tmp/p.md"
out="$(ps check "$tmp/p.md")"; rc=$?
chk "before waves, check fails" "$rc" "1"
has "before waves, w1-a is neither side of cp-1" "$out" "rule 18b: w1-a is neither upstream nor downstream of cp-1"
out="$(ps waves "$tmp/p.md")"; rc=$?
chk "waves exits 0" "$rc" "0"
has "waves reports the checkpoint edge" "$out" "cp-1 depends_on + w1-b"
has "waves reports the next wave's root edge" "$out" "w2-c depends_on + cp-1"
has "waves reports the final gate edge" "$out" "gate depends_on + w2-d"
out="$(ps check "$tmp/p.md")"; rc=$?
chk "after waves, check is clean" "$rc:$out" "0:"
cp "$tmp/p.md" "$tmp/p1.md"
out="$(ps waves "$tmp/p.md")"; rc=$?
chk "waves a second time adds nothing" "$rc:$out" "0:"
chk "waves a second time leaves the file alone" "$(cmp -s "$tmp/p.md" "$tmp/p1.md" && echo same)" "same"
has "block list keeps its form" "$(cat "$tmp/p.md")" "  - cp-1"
has "inline list keeps its form" "$(cat "$tmp/p.md")" "depends_on: [w1-b]"
has "mermaid draws the barrier edge" "$(cat "$tmp/p.md")" "    cp-1 --> w2-c"
out="$($ALTSH "$SCRIPT" check "$tmp/p.md")"; rc=$?
chk "check under $ALTSH is clean" "$rc:$out" "0:"
out="$(ps ready "$tmp/p.md")"
chk "only the wave 1 root is ready" "$out" "w1-a"

echo "== waves refuses to change finished work"
two_wave "$tmp/f.md"; setf "$tmp/f.md" cp-1 status done
cp "$tmp/f.md" "$tmp/f.orig"
out="$(ps waves "$tmp/f.md" 2>&1)"; rc=$?
chk "waves exits 2 on a done gate" "$rc" "2"
has "waves names the done task" "$out" "cp-1, which is done"
chk "waves left the file alone" "$(cmp -s "$tmp/f.md" "$tmp/f.orig" && echo same)" "same"

echo "== rule 18a: the wave structure"
two_wave "$tmp/a1.md"; ps waves "$tmp/a1.md" >/dev/null
setf "$tmp/a1.md" w2-c wave ""
has "18a: a task with no wave" "$(ps check "$tmp/a1.md")" "rule 18a: w2-c has no wave"
two_wave "$tmp/a2.md"; setf "$tmp/a2.md" w2-c wave 6
has "18a: more than 4 waves" "$(ps check "$tmp/a2.md")" "rule 18a: 6 waves; a plan has 2 to 4"
two_wave "$tmp/a3.md"
for id in w2-c w2-d gate; do setf "$tmp/a3.md" $id wave 1; done
setf "$tmp/a3.md" cp-1 checkpoint ""
has "18a: one wave only" "$(ps check "$tmp/a3.md")" "rule 18a: 1 waves; a plan has 2 to 4"
two_wave "$tmp/a4.md"; setf "$tmp/a4.md" cp-1 checkpoint ""
has "18a: a wave with no checkpoint" "$(ps check "$tmp/a4.md")" "rule 18a: wave 1 has 0 checkpoints; it needs 1"
two_wave "$tmp/a5.md"; setf "$tmp/a5.md" gate final_gate ""
has "18a: no final gate" "$(ps check "$tmp/a5.md")" "rule 18a: wave 2 has 0 final gates; it needs 1"
two_wave "$tmp/a6.md"; setf "$tmp/a6.md" w2-d checkpoint true
has "18a: a checkpoint in the last wave" "$(ps check "$tmp/a6.md")" "rule 18a: w2-d is a checkpoint in the last wave"
two_wave "$tmp/a7.md"; setf "$tmp/a7.md" cp-1 checkpoint yes
has "18a: checkpoint must be true or false" "$(ps check "$tmp/a7.md")" "rule 18a: cp-1 checkpoint is yes"
two_wave "$tmp/a8.md"; setf "$tmp/a8.md" w2-c wave 0
has "18a: a wave number below 1" "$(ps check "$tmp/a8.md")" "rule 18a: w2-c wave is 0"
two_wave "$tmp/a9.md"; sed -i '/^target_branch:/d' "$tmp/a9.md"
has "18a: target_branch is required" "$(ps check "$tmp/a9.md")" "rule 18a: target_branch is not set"
two_wave "$tmp/a10.md"; sed -i 's/^target_branch: main$/target_branch: main\nwave_branch: feat\/x-wave/' "$tmp/a10.md"
has "18a: wave_branch needs {n}" "$(ps check "$tmp/a10.md")" "rule 18a: wave_branch has no {n}"

echo "== rule 18b: every task is on one side of each checkpoint"
two_wave "$tmp/b1.md"; ps waves "$tmp/b1.md" >/dev/null
# w1-x joins wave 1 with no edges at all: neither upstream nor downstream of cp-1.
cat >> "$tmp/b1.md" <<'EOF'

## Task: stray

```yaml
id: w1-x
wave: 1
depends_on: []
files: [src/x.sh]
status: pending
```
EOF
out="$(ps check "$tmp/b1.md")"
has "18b: a task beside the checkpoint" "$out" "rule 18b: w1-x is neither upstream nor downstream of cp-1"
two_wave "$tmp/b2.md"; ps waves "$tmp/b2.md" >/dev/null; setf "$tmp/b2.md" w2-d wave 1
has "18b: the wave number disagrees with the graph" "$(ps check "$tmp/b2.md")" "rule 18b: w2-d is in wave 1 but has 1 checkpoints upstream (wave 2)"

echo "== rule 18c: no single-task wave"
two_wave "$tmp/c1.md"; setf "$tmp/c1.md" w1-a wave 2; setf "$tmp/c1.md" w1-a wave_reason "kept back"
has "18c: wave 1 with one task besides its gate" "$(ps check "$tmp/c1.md")" "rule 18c: wave 1 has 1 tasks besides its gate; it needs 2"

echo "== rule 18d: every task reaches its wave's gate"
two_wave "$tmp/d1.md"; ps waves "$tmp/d1.md" >/dev/null
cat >> "$tmp/d1.md" <<'EOF'

## Task: added mid-run

```yaml
id: w2-e
wave: 2
wave_reason: found while running wave 2
added_after_audit: true
depends_on: [cp-1]
files: [src/e.sh]
status: pending
```
EOF
out="$(ps check "$tmp/d1.md")"
has "18d: an added task with no path to the final gate" "$out" "rule 18d: w2-e does not reach gate, the gate of wave 2"
hasnt "18d: that task is still downstream of cp-1" "$out" "rule 18b: w2-e"
ps waves "$tmp/d1.md" >/dev/null
chk "waves then wires it to the gate" "$(ps check "$tmp/d1.md")" ""

echo "== rule 18e: a held-back task states why"
two_wave "$tmp/e1.md"; ps waves "$tmp/e1.md" >/dev/null; setf "$tmp/e1.md" w2-c wave_reason ""
has "18e: wave 2 root with no reason" "$(ps check "$tmp/e1.md")" "rule 18e: w2-c is in wave 2 but its dependencies allow wave 1; give a wave_reason"
two_wave "$tmp/e2.md"; ps waves "$tmp/e2.md" >/dev/null
hasnt "18e: a task after another in its own wave needs no reason" "$(ps check "$tmp/e2.md")" "w2-d"

echo "== the other wave fields"
two_wave "$tmp/g1.md"; ps waves "$tmp/g1.md" >/dev/null
setf "$tmp/g1.md" w1-a cut_sha abc1234
has "cut_sha only on a checkpoint" "$(ps check "$tmp/g1.md")" "rule 18a: w1-a has cut_sha but is not a checkpoint"
two_wave "$tmp/g2.md"; ps waves "$tmp/g2.md" >/dev/null; setf "$tmp/g2.md" cp-1 cut_sha XYZ
has "cut_sha is hex" "$(ps check "$tmp/g2.md")" "rule 18a: cp-1 cut_sha is XYZ"
two_wave "$tmp/g3.md"; ps waves "$tmp/g3.md" >/dev/null; setf "$tmp/g3.md" w2-c added_after_audit maybe
has "added_after_audit is true or audited" "$(ps check "$tmp/g3.md")" "rule 18a: w2-c added_after_audit is maybe"
two_wave "$tmp/g4.md"; ps waves "$tmp/g4.md" >/dev/null; setf "$tmp/g4.md" w2-c added_after_audit audited
chk "added_after_audit: audited passes" "$(ps check "$tmp/g4.md")" ""

echo "== waveinfo"
two_wave "$tmp/i.md"; ps waves "$tmp/i.md" >/dev/null
sed -i 's/^created: 2026-12-17$/created: 2026-12-17\nwave_base: 1111111/' "$tmp/i.md"
setf "$tmp/i.md" w2-c added_after_audit true
out="$(ps waveinfo "$tmp/i.md" cp-1)"
has "waveinfo: wave" "$out" "wave 1"
has "waveinfo: kind" "$out" "kind checkpoint"
has "waveinfo: prev is wave_base for wave 1" "$out" "prev 1111111"
has "waveinfo: the wave's files" "$out" "file src/b.sh"
has "waveinfo: the gate's own files" "$out" "file docs/gate-1.md"
hasnt "waveinfo: no file from another wave" "$out" "file src/c.sh"
has "waveinfo: target" "$out" "target main"
setf "$tmp/i.md" cp-1 cut_sha 2222222
out="$(ps waveinfo "$tmp/i.md" gate)"
has "waveinfo: final gate kind" "$out" "kind final"
has "waveinfo: prev is the previous cut" "$out" "prev 2222222"
has "waveinfo: an unaudited added task" "$out" "unaudited w2-c"
out="$(ps waveinfo "$tmp/i.md" w1-a 2>&1)"; rc=$?
chk "waveinfo refuses a task that is not a gate" "$rc" "2"

echo "== cut records cut_sha on a done checkpoint"
two_wave "$tmp/k.md"; ps waves "$tmp/k.md" >/dev/null
out="$(ps cut "$tmp/k.md" cp-1 abcdef1 2>&1)"; rc=$?
chk "cut refuses a pending checkpoint" "$rc" "2"
setf "$tmp/k.md" cp-1 status done
ps cut "$tmp/k.md" cp-1 abcdef1 >/dev/null; rc=$?
chk "cut on a done checkpoint exits 0" "$rc" "0"
has "cut writes cut_sha" "$(cat "$tmp/k.md")" "cut_sha: abcdef1"
cp "$tmp/k.md" "$tmp/k1.md"
ps cut "$tmp/k.md" cp-1 abcdef1 >/dev/null; rc=$?
chk "cut with the same sha is a no-op" "$rc:$(cmp -s "$tmp/k.md" "$tmp/k1.md" && echo same)" "0:same"
out="$(ps cut "$tmp/k.md" cp-1 1234567 2>&1)"; rc=$?
chk "cut refuses a different sha" "$rc" "2"
has "cut names both shas" "$out" "already cut at abcdef1"
chk "check passes with cut_sha" "$(ps check "$tmp/k.md")" ""

echo "== set running writes wave_base in a wave plan only"
repo="$tmp/repo"; mkdir -p "$repo"; git -C "$repo" init -q
git -C "$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
head="$(git -C "$repo" rev-parse HEAD)"
two_wave "$repo/p.md"; ps waves "$repo/p.md" >/dev/null
ps set "$repo/p.md" w1-a ready >/dev/null; ps set "$repo/p.md" w1-a running >/dev/null
has "wave_base is HEAD" "$(cat "$repo/p.md")" "wave_base: $head"
chk "wave_base is in the frontmatter" "$(awk 'NR > 1 && /^---$/ { exit } /^wave_base:/ { print "fm" }' "$repo/p.md")" "fm"
cp "$repo/p.md" "$repo/p1.md"
ps set "$repo/p.md" w1-a ready >/dev/null; ps set "$repo/p.md" w1-a running >/dev/null
chk "wave_base is written once" "$(rg -c '^wave_base:' "$repo/p.md")" "1"
cat > "$repo/n.md" <<'EOF'
---
title: no waves
created: 2026-12-17
---

## Tasks

## Task: one

```yaml
id: t1
depends_on: []
files: [a.sh]
status: pending
```
EOF
ps render "$repo/n.md"; ps set "$repo/n.md" t1 ready >/dev/null; ps set "$repo/n.md" t1 running >/dev/null
hasnt "a plan without waves gets no wave_base" "$(cat "$repo/n.md")" "wave_base"

out="$(sh "$SCRIPT" 2>&1)"
has "usage lists waves" "$out" "plan-state waves"
has "usage lists waveinfo" "$out" "plan-state waveinfo"
has "usage lists cut" "$out" "plan-state cut"

echo "RESULT: $passes passed, $fails failed"
[ "$fails" -eq 0 ]
