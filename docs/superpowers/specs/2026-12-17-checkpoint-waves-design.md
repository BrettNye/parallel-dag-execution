---
title: checkpoint-waves
created: 2026-12-17
status: approved
---

# Design: opt-in checkpoint waves

## What I found
- Nothing in the plugin knows about waves, branches, a "final gate task", or committing the plan file. `plan-state set` writes the status but never commits it. The trials committed status changes themselves, and the cut depends on that commit.
- The re-audit table in `auditing-artifacts` (which lenses to re-run for which diff) already exists, so the scoped audit can reuse it.
- There is no CHANGELOG yet. The version is 0.7.0, and this change takes it to 0.8.0.
- Your draft's answers say "architect" and "/land". Those are the trial repo's names. In the plugin I'll write "target branch" and leave /land to the host repo.

## Approach (my pick: written edges plus an explicit wave number)
- **Recommended.** Each task carries `wave: N`. A checkpoint task carries `checkpoint: true`, and the last wave's gate task carries `final_gate: true`. A new command, `plan-state waves <plan>`, writes the barrier edges into `depends_on` from those fields: the gate depends on the wave's sinks, and the next wave's roots depend on the gate. `check` then confirms the edges match the wave numbers. Because the edges are ordinary `depends_on`, `ready`, rule 4, preflight, the mermaid block and the auditors all keep working with no change.
- **Rejected: computed edges.** Every consumer (`ready`, rule 4, preflight P2/P4, render, the lenses) would have to learn about waves, and a plan with no checkpoints could drift from today's behaviour.
- **Rejected: waves only from graph position, with no `wave:` field.** The "held back" rule and mid-run additions would then have no stated intent to check against.

## Plan format (applies only when some task has `checkpoint: true`)
- New task fields: `wave`, `checkpoint`, `final_gate`, `wave_reason`, `cut_sha` (written by the executor only), and `added_after_audit` (written by update only).
- New plan fields: `target_branch` (required), `wave_branch` (a name template, default `<plan-branch>-wave-{n}`), `pause_at_checkpoint` (default false), and `wave_base` (written on the first `set running`).

## Validation: a new rule 18 in `plan-state check`, one refusal line per sub-rule
- 18a: there are 2-4 waves, numbered 1..K. Each wave below K has exactly one checkpoint, and wave K has exactly one `final_gate`.
- 18b: every task is upstream or downstream of each checkpoint. A task's wave equals 1 plus the number of checkpoints upstream of it.
- 18c: every wave has at least 2 tasks besides its gate.
- 18d: every task in wave N reaches wave N's gate. This also covers a task added mid-run, because update runs the same check.
- 18e: if a task's `wave` is greater than the highest wave among its non-gate dependencies (1 for a root), it needs a `wave_reason`.

## Clean-cut check: new `skills/executing-dag-plans/wave-cut`, in POSIX sh
- `wave-cut check <plan> <wave>` walks `git rev-list --first-parent <prev-cut>..HEAD`.
  - For a commit with one parent it reads `diff-tree --name-only`.
  - For a merge it reads `show --remerge-diff --name-only`, so a conflict resolution counts and what the merge brought in does not.
  - The allowed files are the wave's `files:` (including the gate's), the plan file, and `<plan-dir>/.audit/<plan>/`.
- Any failed git call, a missing `--remerge-diff` (git older than 2.36), or an unreadable previous cut exits 2. Only a check that ran and found nothing outside the allowed set exits 0.
- `wave-cut cut <plan> <id>` makes the cut and is safe to run again:
  1. Run the check.
  2. `set done`.
  3. Commit the plan file. That commit is the cut.
  4. Create the branch at the cut.
  5. Record `cut_sha` in a later commit.
- On resume it finds an existing cut and does not cut again:
  - a branch already at the cut: record `cut_sha`;
  - the checkpoint is `done` but there is no branch: find the first-parent commit that flipped its status;
  - a branch pointing anywhere else: halt.

## Executor
- When a checkpoint task's review passes, the executor runs `wave-cut cut` and prints the branch and sha. At that point the plugin hands over: opening, reviewing and merging the merge request belong to the host repo.
- It then carries on with the next wave, or ends the run cleanly if `pause_at_checkpoint` is set. Resume runs the same idempotent cut before its first tick.
- Every rule for plans without checkpoints is unchanged. No status commits are added.

## Skill text
- **Writing.** When to use waves: 20 or more tasks, where wave 1 can be in review while wave 2 runs. Watch for an early task that changes behaviour before its consumer lands. Add a checkpoint task body template carrying the gate rules from item 5 of your brief: compare named failures at the tip against the base; cover every affected project; the base moves to the newest target-branch commit after a merge-back; long gates run detached and can be resumed; a re-run is skipped when the target branch hasn't moved.
- **Executing.** A "merging a wave branch back" section: `--no-ff`, only between ticks with nothing running, and never while that wave's gate re-run is failing or unfinished.
- **Updating.** In a wave plan, mark added tasks `added_after_audit: true` and require 18d.
- **Auditing.** `/audit-plan --scope added`: audit only the added tasks and the edges they change, choose lenses from the existing re-audit table, and record the ids it audited. At a checkpoint the executor warns, but does not halt, if the wave holds unaudited added tasks.

## Tests (each one fails when its rule is removed)
- `tests/plan-state/waves.test.sh`: one refusing fixture per 18a-18e, a passing two-wave fixture, and a `waves` command that adds its edges idempotently.
- `tests/plan-state/unchanged.test.sh`: `check`, `render`, `tree` and `ready` on every existing plan and fixture match golden output captured from master before the change.
- `tests/wave-cut/*.test.sh`, on scratch repos:
  - a clean cut;
  - a stray file;
  - a merge whose brought-in files are ignored;
  - a conflict resolution that is caught;
  - each setup failure exits 2;
  - a dry run of the example plan: cut, kill, resume, one branch;
  - a second cut that does nothing.
- An example plan, `docs/examples/two-wave-plan.md`, that validates.

## Docs and release
- `plan-format.md` gets rule 18 and the fields. Add `.gitattributes` entries, CHANGELOG.md, the README, and bump `plugin.json` to 0.8.0.

## Decisions on the open items (approved 2026-12-17)
1. `cut_sha` is recorded in a commit after the cut; the branch is the first record, the field the durable one.
2. Unaudited added tasks at a checkpoint warn, not halt: an unattended run has nobody to ask.
3. The default wave branch name is `<plan-branch>-wave-{n}`.
