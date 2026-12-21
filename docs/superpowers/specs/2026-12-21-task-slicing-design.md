# Task slicing: no rule (decision)

Status: decided 2026-12-21. No change to skills, scripts or rules.

## Question

Should `writing-dag-plans` tell authors to slice tasks vertically (one feature through every
layer) or risk-first (the most uncertain piece first), rather than horizontally (all schema,
then all API, then all UI)? If so, should that be a mechanical check rather than prose?

## Why it came up

A comparison with addyosmani/agent-skills (commit 57d90c8, MIT). Its
`planning-and-task-breakdown` skill says "Slice Vertically", and its `incremental-implementation`
skill names vertical, contract-first and risk-first strategies. Neither this plugin's 0.7.0
release nor `master` has any rule about slicing. The question did not come from a failed run.

## Decision

Add no slicing rule. Without a failure to prevent, the rule would only express a preference.

## Evidence

- **agent-skills has no evidence either.** Its slicing guidance is a self-applied checklist and
  red-flag list. No reviewer or tool enforces it, and it never weighs slicing against parallel
  execution.
- **Wide plans ran cleanly here.** `docs/superpowers/plans/2026-11-17-named-tests.md` has 16
  tasks, 9 of them roots. It finished all 16 tasks in all 6 runs with no BLOCKED and no
  plan-caused interventions (`experiments/d2-gate2-ablation/REPORT.md:161`). The
  seams-and-ground-truth plan (15 tasks, 5 roots) and the d1 prerequisites plan (6 roots) also
  finished in full.
- **No record of harm.** A search of plans, `.audit/` records, experiments, proposals and git
  history found nothing about horizontal, vertical or risk-first slicing, and no revert or fix
  commit traced to the order of a plan's tasks.
- **Rework had other causes.** The one measurement of rework found every rework-causing defect
  was an acceptance criterion that could not fail, and none was a decomposition finding
  (`docs/proposals/2026-07-29-audit-cycle-reduction.md:36`). S12–S15 answer that.
- **Seam defects already have checks.** Gaps between parallel tasks led to H9 (consumer
  depends on definer), H10 (missing producer), S11 (unanchored cross-cut contract) and S18
  (a prompt reads an input its reader is never given). Those checks close the gap a vertical
  slice is meant to close, without giving up parallel width.

## Why a rule would hurt

- **It conflicts with H3.** H3 refuses a task whose `files:` span two subsystems unless it is a
  wiring task. A "schema + API + UI" slice breaks H3 as written.
- **It works against S5 and the plugin's purpose.** Parallel dispatch rewards wide,
  independent tasks. Vertical slices make longer chains and fewer roots.
- **Risk ordering is the wrong fix for what did turn up late.** The late surprises on record
  were facts about the outside world: the Bash timeout not killing `verify-tests`, and
  `verify-tests` taking 606–1710 s against an estimate of 85 s (d2 REPORT). A probe would have
  found them. Reordering the tasks would not have.

## Approaches considered

1. **No rule, record the decision (chosen).** It costs this note, and the next comparison
   will not redo the analysis.
2. **A wave check in `plan-state`.** Flag a task that produces a contract when that
   contract's consumer sits in a later wave. This would turn the prose at
   `skills/writing-dag-plans/SKILL.md:261` into a check. It is the nearest gap with some
   support (the consuming repo's wave trial; backlog B6). Not chosen here because it is a
   different question from slicing. It is a candidate for its own brainstorm and spec.
3. **A soft rule suggesting an early probe task** when a plan rests on an unmeasured fact
   about the outside world. It rests on one experiment, and only judgment could detect the
   condition. Not chosen.

Porting "Slice Vertically" as an S-rule was dropped before the comparison, for the reasons in
"Why a rule would hurt".

## Checkpoint waves already cover the wave-level property

The useful part of vertical slicing is that each step leaves the trunk working. Checkpoint
waves already require that of each wave: "a wave must build, pass its tests and leave the
target branch working on its own" (`SKILL.md:265`). That is prose and unchecked. Approach 2
is where a check for it would start.

## What would reopen this

- **Backlog E1** (`docs/proposals/2026-11-12-charters-and-waves-backlog.md`, "Measure which
  layer catches what"). Sort the 86 review threads on five MRs in the consuming repo by the
  layer that should have caught them. Reopen if a real share of them are late integration
  bugs between layers that H9, H10, S11 and S18 did not catch.
- A plan run whose record shows a wave or a branch failing because a layer built early was
  wrong, and a vertical cut would have shown it sooner.
