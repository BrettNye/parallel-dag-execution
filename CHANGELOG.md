# Changelog

This file starts at 0.8.0. For earlier versions, see the git history and the tags `v0.2.0`
to `v0.4.0`.

## 0.8.0 — 2026-12-17

### Added: checkpoint waves (opt-in)

One plan and one gate 2 can now ship as 2 to 4 merge requests cut while the plan runs, so
review of wave 1 can start before wave 2 is done. It is off by default: the two trial plans
showed that the mechanics hold, but not that delivery is faster, and every checkpoint costs a
full gate run. Design: `docs/superpowers/specs/2026-12-17-checkpoint-waves-design.md`.
Example: `docs/examples/two-wave-plan.md`.

- **Plan format.** These task fields are new: `wave`, `checkpoint: true`, `final_gate: true`,
  `wave_reason`, `added_after_audit`, and `cut_sha` (written by the tools). These plan fields are
  new: `target_branch`, `wave_branch`, `pause_at_checkpoint`, and `wave_base` (written by the
  tools).
- **`plan-state check` rule 18.** It has five parts:
  - 18a: 2 to 4 waves, with one gate each;
  - 18b: every task is upstream or downstream of each checkpoint;
  - 18c: no single-task wave;
  - 18d: every task reaches its wave's gate, including tasks added mid-run;
  - 18e: a task held back from the earliest wave its dependencies allow states a reason.
- **`plan-state waves`** writes the barrier edges into `depends_on:` and changes nothing on a
  second run. `plan-state waveinfo` and `plan-state cut` serve `wave-cut`. In a wave plan,
  `plan-state set ... running` records `wave_base` the first time.
- **`skills/executing-dag-plans/wave-cut`** has two commands:
  - `check` is the clean-cut check. It walks first-parent history since the previous cut, and
    reads a merge's own edits with `--remerge-diff`. Any setup failure exits 2.
  - `cut` marks the checkpoint task done, commits (the cut), creates the wave branch there and
    records `cut_sha`. It is safe to run again on resume and never cuts twice.
- **Skills.** Each skill gained a part of the feature:
  - writing: when to use waves, and a checkpoint task's gate rules;
  - executing: the checkpoint step, merging a wave branch back, and resume;
  - updating: tasks added to a wave plan;
  - auditing: a scoped audit of tasks added after gate 2 (`/audit-plan --scope added`).

The plugin hands over at the cut. Opening, reviewing and merging the wave's merge request
belong to the host repo's own process.

### Unchanged

A plan without wave fields validates, renders and executes exactly as in 0.7.0.
`tests/plan-state/unchanged.test.sh` checks this against 73 plans and fixtures. It compares
the output of `check`, `ready`, `tree`, `render` and `set` with golden output captured from
0.7.0's `plan-state`.
