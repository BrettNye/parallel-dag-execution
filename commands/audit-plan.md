---
description: Audit a DAG plan with parallel lenses before execution (gate 2)
---

Invoke the `auditing-artifacts` skill at **gate 2** on the following plan: $ARGUMENTS

If `$ARGUMENTS` is empty, ask which plan to audit. Locate the plan's parent spec —
if it cannot be found, say so and audit coverage against what the plan claims to
deliver, noting the limitation.

**The spec is approved and frozen.** No lens may reopen a spec design decision;
this gate asks only whether the plan honors the spec and will execute safely.

Use the plan lens set (`./lenses-plan.md` — all eight lenses unless the user named
a subset), dispatch them in one message, then reconcile.

If the user asks which lenses are worth running — or is weighing the cost against just
executing — show them the overlap table in `auditing-artifacts` step 4. A plan from
`writing-dag-plans` has already passed H1–H11 and S1–S18, which largely cover
`dag-integrity` and `context-sufficiency`. S12–S15 also cover the four recurring
acceptance-criteria failure shapes, and S16 covers rendered-surface verification
ownership — but no rule touches `coverage` beyond S16, or `coherence` or `ambiguity`
at all. Do not narrow the set on your own judgement; give them the table and let them
choose.

Pass `--full` through if present, to force a whole-artifact re-audit instead of a
diff-scoped one.

With `--scope added`, run the scoped audit of tasks added after gate 2 instead
(`auditing-artifacts` §Scoped audit of added tasks): only the tasks marked
`added_after_audit: true` and the edges they change, in a plan with checkpoint waves.

Do not fix the findings as part of this command, and do not mutate any task that
is `running`, `done`, `failed`, or `skipped` — plan history is immutable. Report
the verdict, record the audit in the plan, and let the author decide.
