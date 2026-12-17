#!/usr/bin/env bash
# Test suite for skills/executing-dag-plans/wave-cut: the clean-cut check and the cut.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
WC="$REPO/skills/executing-dag-plans/wave-cut"
PS="$REPO/skills/writing-dag-plans/plan-state"
[ -f "$WC" ] || { echo "FAIL: wave-cut not found at $WC" >&2; exit 1; }
command -v rg >/dev/null 2>&1 || { echo "tests need rg (ripgrep)" >&2; exit 2; }
if command -v dash >/dev/null 2>&1; then ALTSH=dash; else ALTSH=sh; echo "NOTE: dash not installed - alt-shell cases run under sh"; fi
fails=0; passes=0
ok()   { passes=$((passes+1)); echo "  PASS: $1"; }
bad()  { fails=$((fails+1));  echo "  FAIL: $1"; }
chk()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected [$3] got [$2])"; fi; }
has()  { if printf '%s\n' "$2" | grep -qF -- "$3"; then ok "$1"; else bad "$1 (missing [$3] in: $2)"; fi; }
hasnt(){ if printf '%s\n' "$2" | grep -qF -- "$3"; then bad "$1 (unexpected [$3] in: $2)"; else ok "$1"; fi; }

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_NOSYSTEM=1 HOME="$tmp/home"; mkdir -p "$HOME"
ps() { sh "$PS" "$@"; }
wc_() { sh "$WC" "$@"; }

plan_text() {
cat <<'EOF'
---
title: two waves
created: 2026-12-17
target_branch: main
---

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
wave_reason: needs the parser reviewed first
depends_on: [w1-b]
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
run() { ps set "$P" "$1" ready >/dev/null && ps set "$P" "$1" running >/dev/null; }
work() {  # work <id> <file>: run a task, commit its file, mark it done
  run "$1"; mkdir -p "$(dirname "$R/$2")"; echo "$1" >> "$R/$2"
  git -C "$R" add "$2" && git -C "$R" commit -q -m "feat: $1"
  ps set "$P" "$1" done >/dev/null
}
# A repo on branch plan with wave 1 built and cp-1 running (its review passed).
# main has README.md and shared.txt; the plan branch changed shared.txt before wave_base.
# Built once, then copied: a repo copies cleanly with cp -R, and building it is slow where
# process start-up is (Windows).
mkrepo() {
  [ -d "$tmp/template" ] || buildrepo "$tmp/template"
  cp -R "$tmp/template" "$1"; R="$1"; P="$R/docs/plan.md"
}
buildrepo() {
  R="$1"; P="$R/docs/plan.md"
  mkdir -p "$R/docs"; git -C "$R" init -q -b main
  echo readme > "$R/README.md"; printf 'one\n' > "$R/shared.txt"
  git -C "$R" add . && git -C "$R" commit -q -m init
  git -C "$R" switch -q -c plan
  printf 'plan side\n' > "$R/shared.txt"; git -C "$R" commit -q -am "prep before the plan runs"
  plan_text > "$P"; ps waves "$P" >/dev/null; ps render "$P"
  git -C "$R" add docs/plan.md && git -C "$R" commit -q -m "docs: plan"
  work w1-a src/a.sh
  work w1-b src/b.sh
  run cp-1; echo "gate 1 ok" > "$R/docs/gate-1.md"
  mkdir -p "$R/docs/.audit/plan.md"; echo "lens" > "$R/docs/.audit/plan.md/lens-x.md"
  git -C "$R" add docs && git -C "$R" commit -q -m "chore: gate 1 record and audit"
}

echo "== check: a clean wave"
mkrepo "$tmp/r1"
out="$(wc_ check "$P" cp-1)"; rc=$?
chk "clean wave exits 0" "$rc" "0"
has "clean wave says so" "$out" "wave-cut: wave 1 clean:"
out="$($ALTSH "$WC" check "$P" cp-1)"; rc=$?
chk "clean wave under $ALTSH exits 0" "$rc" "0"

echo "== check: a stray file"
mkrepo "$tmp/r2"
echo x > "$R/stray.sh"; git -C "$R" add stray.sh && git -C "$R" commit -q -m stray
out="$(wc_ check "$P" cp-1)"; rc=$?
chk "stray file exits 1" "$rc" "1"
has "stray file is named" "$out" "touches stray.sh, outside wave 1"

echo "== check: a merge's brought-in files are not counted"
mkrepo "$tmp/r3"
git -C "$R" switch -q main; echo other > "$R/other.txt"; git -C "$R" add other.txt; git -C "$R" commit -q -m "main: other"
git -C "$R" switch -q plan; git -C "$R" merge -q --no-ff --no-edit main
out="$(wc_ check "$P" cp-1)"; rc=$?
chk "a clean merge from main is clean" "$rc" "0"
hasnt "other.txt is not reported" "$out" "other.txt"

echo "== check: a conflict resolution is counted"
mkrepo "$tmp/r4"
git -C "$R" switch -q main; printf 'main side\n' > "$R/shared.txt"; git -C "$R" commit -q -am "main: shared"
git -C "$R" switch -q plan; git -C "$R" merge -q --no-edit main >/dev/null 2>&1
printf 'resolved\n' > "$R/shared.txt"; git -C "$R" add shared.txt; git -C "$R" commit -q --no-edit
out="$(wc_ check "$P" cp-1)"; rc=$?
chk "conflict resolution outside the wave exits 1" "$rc" "1"
has "conflict resolution names the file" "$out" "touches shared.txt"

echo "== check: an edit slipped into a merge is counted"
mkrepo "$tmp/r5"
git -C "$R" switch -q main; echo other > "$R/other.txt"; git -C "$R" add other.txt; git -C "$R" commit -q -m "main: other"
git -C "$R" switch -q plan; git -C "$R" merge -q --no-ff --no-commit main
echo extra >> "$R/README.md"; git -C "$R" add README.md; git -C "$R" commit -q --no-edit
out="$(wc_ check "$P" cp-1)"; rc=$?
chk "evil merge exits 1" "$rc" "1"
has "evil merge names its own edit" "$out" "touches README.md"
hasnt "evil merge does not name what it brought in" "$out" "other.txt"

echo "== check: setup failures exit 2, never 0"
mkrepo "$tmp/r6"
cp "$P" "$tmp/r6.plan"
sed -i '/^wave_base:/d' "$P"
out="$(wc_ check "$P" cp-1 2>&1)"; rc=$?
chk "no wave_base exits 2" "$rc" "2"; has "no wave_base says why" "$out" "no previous cut"
cp "$tmp/r6.plan" "$P"; sed -i 's/^wave_base: .*/wave_base: 0000000/' "$P"
out="$(wc_ check "$P" cp-1 2>&1)"; rc=$?
chk "wave_base not a commit exits 2" "$rc" "2"
cp "$tmp/r6.plan" "$P"
mainsha="$(git -C "$R" rev-parse main)"; git -C "$R" switch -q main; echo m > "$R/m.txt"; git -C "$R" add m.txt; git -C "$R" commit -q -m m
offsha="$(git -C "$R" rev-parse HEAD)"; git -C "$R" switch -q plan
sed -i "s/^wave_base: .*/wave_base: $offsha/" "$P"
out="$(wc_ check "$P" cp-1 2>&1)"; rc=$?
chk "wave_base not an ancestor exits 2" "$rc" "2"; has "not an ancestor says why" "$out" "not an ancestor of HEAD"
cp "$tmp/r6.plan" "$P"
out="$(wc_ check "$P" nope 2>&1)"; rc=$?
chk "unknown gate exits 2" "$rc" "2"
cp "$P" "$tmp/outside.md"
out="$(wc_ check "$tmp/outside.md" cp-1 2>&1)"; rc=$?
chk "plan outside a repository exits 2" "$rc" "2"
mkdir -p "$tmp/fakebin"
cat > "$tmp/fakebin/git" <<EOF
#!/bin/sh
for a in "\$@"; do [ "\$a" = --remerge-diff ] && { echo "unknown option" >&2; exit 128; }; done
exec "$(command -v git)" "\$@"
EOF
chmod +x "$tmp/fakebin/git"
out="$(PATH="$tmp/fakebin:$PATH" sh "$WC" check "$P" cp-1 2>&1)"; rc=$?
chk "git without --remerge-diff exits 2" "$rc" "2"; has "old git says why" "$out" "remerge-diff"
cat > "$tmp/fakebin/git" <<EOF
#!/bin/sh
[ "\$3" = rev-list ] || [ "\$4" = rev-list ] || [ "\$5" = rev-list ] || exec "$(command -v git)" "\$@"
case " \$* " in *" --first-parent "*) exit 128 ;; esac
exec "$(command -v git)" "\$@"
EOF
out="$(PATH="$tmp/fakebin:$PATH" sh "$WC" check "$P" cp-1 2>&1)"; rc=$?
chk "a failing rev-list exits 2" "$rc" "2"

echo "== cut: makes the cut once"
mkrepo "$tmp/r7"
before="$(git -C "$R" rev-parse HEAD)"
out="$(wc_ cut "$P" cp-1)"; rc=$?
chk "cut exits 0" "$rc" "0"
has "cut names the branch" "$out" "on branch plan-wave-1"
cut="$(git -C "$R" rev-parse plan-wave-1)"
chk "the cut's parent is where we were" "$(git -C "$R" rev-parse "$cut^")" "$before"
has "the cut commit marks cp-1 done" "$(git -C "$R" log -1 --format=%s "$cut")" "cp-1 done, cut wave 1"
git -C "$R" show "$cut:docs/plan.md" > "$tmp/atcut.md"
has "the cut commit has cp-1 done" "$(ps waveinfo "$tmp/atcut.md" cp-1)" "status done"
chk "cut_sha recorded" "$(rg -c "^cut_sha: $cut$" "$P")" "1"
chk "the record is committed" "$(git -C "$R" status --porcelain)" ""
n1="$(git -C "$R" rev-list --count HEAD)"
out="$(wc_ cut "$P" cp-1)"; rc=$?
chk "a second cut exits 0" "$rc" "0"
has "a second cut says it was made" "$out" "already cut"
chk "a second cut adds no commit" "$(git -C "$R" rev-list --count HEAD)" "$n1"
chk "a second cut leaves the branch" "$(git -C "$R" rev-parse plan-wave-1)" "$cut"

echo "== cut: wave 2 checks from the previous cut"
work w2-c src/c.sh
out="$(wc_ check "$P" gate)"; rc=$?
chk "wave 2 is clean from the cut" "$rc" "0"
has "wave 2 counts from the cut" "$out" "since $(printf '%s' "$cut" | cut -c1-7)"
out="$(wc_ cut "$P" gate 2>&1)"; rc=$?
chk "the final gate is not cut" "$rc" "2"

echo "== cut: a dirty wave is not cut"
mkrepo "$tmp/r8"
echo x > "$R/stray.sh"; git -C "$R" add stray.sh && git -C "$R" commit -q -m stray
out="$(wc_ cut "$P" cp-1 2>&1)"; rc=$?
chk "dirty cut exits 1" "$rc" "1"
has "cp-1 stays running" "$(ps waveinfo "$P" cp-1)" "status running"
chk "no wave branch" "$(git -C "$R" branch --list plan-wave-1)" ""

echo "== cut: resume after a crash"
mkrepo "$tmp/r9"   # crashed after set done, before the commit
ps set "$P" cp-1 done >/dev/null
out="$(wc_ cut "$P" cp-1)"; rc=$?
chk "resume: uncommitted done is cut" "$rc" "0"
has "resume: the cut commit is made" "$(git -C "$R" log -1 --format=%s plan-wave-1)" "cp-1 done, cut wave 1"
mkrepo "$tmp/r10"  # crashed after the cut commit, before the branch
ps set "$P" cp-1 done >/dev/null; git -C "$R" commit -q -am "chore(plan): cp-1 done"
cut="$(git -C "$R" rev-parse HEAD)"
out="$(wc_ cut "$P" cp-1)"; rc=$?
chk "resume: committed done exits 0" "$rc" "0"
chk "resume: branch at the earlier cut" "$(git -C "$R" rev-parse plan-wave-1)" "$cut"
chk "resume: one cut_sha" "$(rg -c "^cut_sha: $cut$" "$P")" "1"
mkrepo "$tmp/r11"  # a branch of that name already points elsewhere
git -C "$R" branch plan-wave-1 main
out="$(wc_ cut "$P" cp-1 2>&1)"; rc=$?
chk "a branch elsewhere exits 2" "$rc" "2"; has "a branch elsewhere is not cut again" "$out" "not cutting again"
chk "the other branch is untouched" "$(git -C "$R" rev-parse plan-wave-1)" "$(git -C "$R" rev-parse main)"

echo "== cut: a cut already committed is still checked"
mkrepo "$tmp/r13"  # done committed by hand, with a stray commit before it
echo x > "$R/stray.sh"; git -C "$R" add stray.sh && git -C "$R" commit -q -m stray
ps set "$P" cp-1 done >/dev/null; git -C "$R" commit -q -am "chore(plan): cp-1 done"
out="$(wc_ cut "$P" cp-1 2>&1)"; rc=$?
chk "committed done over a stray commit exits 1" "$rc" "1"
has "committed done names the stray file" "$out" "touches stray.sh, outside wave 1"
chk "committed done over a stray commit makes no branch" "$(git -C "$R" branch --list plan-wave-1)" ""
chk "committed done over a stray commit records no cut_sha" "$(rg -c '^cut_sha:' "$P")" ""

echo "== cut: widening the checkpoint's files: clears a refused cut"
sed -i 's|^files: \[docs/gate-1.md\]$|files: [docs/gate-1.md, stray.sh]|' "$P"
git -C "$R" commit -q -am "chore(plan): cp-1 files: take stray.sh"
out="$(wc_ cut "$P" cp-1)"; rc=$?
chk "widened done checkpoint cuts" "$rc" "0"
mkrepo "$tmp/r14"  # refused while running, then widened
echo x > "$R/stray.sh"; git -C "$R" add stray.sh && git -C "$R" commit -q -m stray
out="$(wc_ cut "$P" cp-1 2>&1)"; rc=$?
chk "running checkpoint over a stray commit exits 1" "$rc" "1"
sed -i 's|^files: \[docs/gate-1.md\]$|files: [docs/gate-1.md, stray.sh]|' "$P"
chk "the widened plan still checks" "$(ps check "$P" >/dev/null 2>&1; echo $?)" "0"
out="$(wc_ cut "$P" cp-1)"; rc=$?
chk "widened running checkpoint cuts" "$rc" "0"
has "widened running checkpoint names the branch" "$out" "on branch plan-wave-1"

echo "== cut: wave_branch template and pause"
mkrepo "$tmp/r12"
sed -i 's/^target_branch: main$/target_branch: main\nwave_branch: review\/demo-{n}\npause_at_checkpoint: true/' "$P"
git -C "$R" commit -q -am "plan settings"
out="$(wc_ cut "$P" cp-1)"; rc=$?
chk "template cut exits 0" "$rc" "0"
has "template names the branch" "$out" "on branch review/demo-1"
has "pause is reported" "$out" "pause_at_checkpoint is set"

out="$(sh "$WC" 2>&1)"; rc=$?
chk "usage exits 2" "$rc" "2"; has "usage lists cut" "$out" "wave-cut cut"

echo "RESULT: $passes passed, $fails failed"
[ "$fails" -eq 0 ]
