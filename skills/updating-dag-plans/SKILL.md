---
name: updating-dag-plans
description: Use to mutate a DAG plan mid-flight — add tasks, remove tasks, modify task bodies or `files:` scope, or rewire `depends_on:` edges. Operates only on `pending` and `ready` tasks; refuses to touch `running`, `done`, `failed`, or `skipped` history, except to widen the `files:` of a checkpoint whose wave cut was refused. Pairs with `writing-dag-plans` (same validation rules) and `executing-dag-plans` (which reads fresh state on every tick, so updates between ticks are safe).
---

# Updating DAG Plans

Mutate an in-flight or partially-executed DAG plan without breaking resumability. Apply between executor ticks. The controller handles one turn at a time, so an update runs while no tick is in progress, and the next tick reads the updated plan. Subagents may still be working while you update, but their tasks are `running` and therefore immutable, so an update cannot change work under a running subagent.

## When to use

- An `executing-dag-plans` run is in progress (or has paused/failed) and you need to add, remove, or change a task.
- You realized a task's spec was wrong and want to fix it before the implementer dispatches.
- You discovered a missed dependency and want to add a `depends_on:` edge.
- You need to widen or narrow a task's `files:` scope.

## When NOT to use

- The plan hasn't been executed yet — just edit with `writing-dag-plans` (same validation, simpler entry point).
- You want to mutate `running` / `done` / `failed` / `skipped` tasks. **You can't.** History is immutable. (The one exception: adding paths to the `files:` of a checkpoint whose cut was refused, §Plans with checkpoint waves.) Re-plan from scratch if the existing run produced incoherent state.

## Required reading

- `../writing-dag-plans/plan-format.md` — canonical *structural* contract and validation rules.
- `../writing-dag-plans/plan-quality.md` — canonical *decomposition-quality* contract (DRY, Single Responsibility, SoC, best-practice signals). Hard rules H1-H11 and soft heuristics S1-S18 — S12-S15 are the acceptance-criteria falsifiability set, so re-run them on any task whose ACs you edit.

Updates that add new tasks or modify task bodies/scope must pass BOTH validations, same as fresh authoring.

## The hard invariant

```
Mutable: status in { pending, ready }
Immutable: status in { running, done, failed, skipped }
```

Updating a task in any of the four immutable statuses is **refused** (one narrow exception, for a checkpoint whose cut was refused: §Plans with checkpoint waves) — the skill explains why and exits without mutating the plan file. The reasoning:

- `running`: an implementer is mid-task. Changing its spec under it produces undefined behavior.
- `done`: the work shipped. Editing the spec retroactively desynchronizes plan from reality.
- `failed`: the failure cascade has already marked downstream `skipped`. Reverting the failure mid-cascade leaves an inconsistent state.
- `skipped`: same logic as failed — changing this requires undoing the cascade, which is what re-planning is for.

If the user genuinely needs to mutate immutable history, the answer is to author a new plan (or a follow-up plan) — not to corrupt the existing one.

## Operations supported

| Op | Pre-condition | Behavior |
|---|---|---|
| **Add task** | None | Prompt for `id`, `depends_on`, `files`, body. Validate per `plan-format.md`. Insert into `## Tasks` section. New task starts `status: pending`. Re-render mermaid + ASCII. |
| **Remove task** | Target's status is `pending`. No other non-`pending` task depends on it. | If other `pending` tasks depend on it, prompt user: rewire those deps to the target's parents, or refuse. Delete the task block. Re-render. |
| **Modify body** | Target's status is `pending` or `ready`. | Replace the task body (everything after the YAML block). No structural re-validation needed, except `plan-state preflight` (step 5). Re-render only if body change affects mermaid label. |
| **Modify `files:`** | Target's status is `pending`, or it is a checkpoint whose cut was refused (add paths only; §Plans with checkpoint waves). | Update the `files:` list in the YAML block. Re-run full file-scope conflict detection across the entire DAG. May surface new conflicts requiring additional `depends_on:` edges. |
| **Rewire `depends_on:`** | All affected tasks' statuses are `pending`. | Update `depends_on:` for the target. Re-run topo-sort + cycle detection + file-scope conflict detection. |
| **Modify tier hint** (`model_hint`, `spec_reviewer_hint`, `quality_reviewer_hint`) | Target's status is `pending` or `ready` | Update YAML field. Re-validate enum (`cheap | standard | opus`, rule #7). No mermaid re-render (label doesn't show tier). |
| **Modify plan-level default hint** (`default_*_hint` in frontmatter) | At least one task is `pending` or `ready` | Update frontmatter field. Re-validate enum (rule #8). Affects all tasks lacking a per-task override and not yet `running`/`done`/`failed`/`skipped`. Refuse if every task is already immutable. |
| **Modify review mode** (`review_mode`) | Target's status is `pending` or `ready` | Update YAML field. Re-validate enum (`merged | split`, rule #9). No mermaid re-render (label doesn't show review mode). |
| **Modify plan-level default review mode** (`default_review_mode`) | At least one task is `pending`/`ready` | Update frontmatter. Re-validate enum (rule #10). Affects all tasks lacking a per-task override and not yet immutable. Refuse if every task is immutable. |

No operation changes a task's `review_rounds:` field. It counts the task's fix rounds against the review cap, and lowering it would hand a looping task more rounds. Modify body replaces only the text after the YAML block, so the field stays.

A task's `tests:` list may be edited on `pending` and `ready` tasks like any other field; `plan-state check` validates the result (rule 16). No operation writes or changes a task's `base_sha:` field. `plan-state set ... running` records it the first time a task runs, and `verify-tests` treats everything after that commit as the task's change; editing it would let a task's named tests be checked against the wrong starting point, the same reason `review_rounds:` is left alone.

> **Why `ready` is mutable for tier hints:** Unlike `files:` (mutable only on `pending`, because a `ready` task queues for the next tick and a file-scope change could conflict with a running sibling; the one exception is a refused checkpoint, §Plans with checkpoint waves), tier hints don't interact with the parallelism contract — mutating a `ready` task's tier between ticks is safe; the next tick reads fresh state and dispatches at the new resolved tier.

> **Why `ready` is mutable for `review_mode`:** `ready` is mutable for `review_mode` for the same reason as tier hints — it doesn't interact with the parallelism contract; the next tick reads fresh state and dispatches the resolved review mode. `running`/`done`/`failed`/`skipped` remain immutable.

## Process

1. **Read the plan file.** Parse mermaid block (or skip — it'll be regenerated), all task YAML blocks and bodies.

2. **Determine the operation** from the user's request. If ambiguous, ask.

3. **Check the pre-condition.** If violated, refuse with a specific error:
   - "Cannot modify task-3 because its status is `done`. Done tasks are immutable history. If you need to revisit task-3's work, author a new task."
   - "Cannot remove task-2 because task-5 (`ready`) depends on it. Either complete task-5 first, change its dependency, or remove it as well."

4. **Apply the mutation in memory.**

5. **Re-run structural validation** per `plan-format.md` rules:
   - Unique ids.
   - No cycles.
   - All `depends_on:` resolve.
   - File-disjoint parallel branches.
   - Required fields present.

   If structural validation fails, refuse with a specific error pointing to the violation. Do not mutate the file.

   Apply the mutation to a copy (`<plan>.draft.md`) and run `sh ../writing-dag-plans/plan-state check <copy>`. It covers these rules and rules 7–17 and prints one line per violation; any output is a refusal. Replace the plan with the copy only in step 9.

   For every operation that adds a task, changes a task's body, `files:` or
   `depends_on:`, or removes a task, also run `sh ../writing-dag-plans/plan-state
   preflight` on the copy, after `check`, and on the plan as it was before the edit.
   Match findings on (check id, task id, path without its line suffix). An error on the
   copy refuses the update when it is on a task the operation changed (added, or whose
   body, `files:` or `depends_on:` it changed), or when the plan before the edit did not
   have it as an error. If the plan before the edit fails `check`, every error on the
   copy counts as new. Other errors, and all warnings, are shown with step 6's soft
   warnings under its "save anyway? (y/N)" prompt.

6. **Re-run quality validation** per `plan-quality.md` (only on the tasks affected by the operation — existing `pending`/`ready` tasks not touched by this update keep their previous state). Specifically:
   - On **add task**: run hard rules H1-H11 on the new task. Run soft heuristics S1, S5, S8, S11 on the updated DAG.
   - On **modify body**: run H1, H2, H4, H5, H9, H10, H11 on the modified task. Run S2-S4, S6, S8 on it.
   - On **modify `files:`**: run H3 on the modified task. Run S2 on it. Run H10 on the modified task and its consumers.
   - On **rewire `depends_on:`**: run S1, S5, H9, H10, S11 on the updated DAG.
   - On **remove task**: no quality re-validation needed (removing tasks doesn't introduce new quality issues).
   - On **modify tier hint** / **modify plan-level default hint**: re-validate the enum (rules #7/#8). Run S9 on the affected task(s). No structural re-validation needed (tier hints don't affect the DAG).
   - On **modify review mode** / **modify plan-level default review mode**: re-validate the enum (rules #9/#10). Run S10 on the affected task(s). No structural re-validation needed (review mode doesn't affect the DAG).

   Hard rule failure → refuse with rule + task + fix. Soft heuristic warnings → present and ask "save anyway? (y/N)" — default N.

7. **Regenerate the mermaid block** from scratch with current statuses (preserving `done` / `failed` / `skipped` coloring on existing tasks): `plan-state render <copy>`.

8. **Render the ASCII tree to terminal** so the user can sanity-check the new shape: `plan-state tree <copy>`.

9. **Write the plan file** in place by replacing it with the copy.

10. **Hand off** to the user: "Plan updated. Resume execution with `/parallel-dag-execution:execute <plan>`."

## Hard rules

- NEVER mutate `running` / `done` / `failed` / `skipped` tasks. Refuse with a clear error. The one exception is widening a refused checkpoint's `files:` (§Plans with checkpoint waves).
- NEVER add a `depends_on:` edge that creates a cycle.
- NEVER let two tasks share an entry in `files:` without a `depends_on:` path between them.
- Persist the new plan only if all validations pass. Partial writes are forbidden — if any rule fails after mutation, refuse and leave the file untouched.
- Regenerate the mermaid block in place — never duplicate it, never append.
- Status field on existing tasks is NEVER modified by this skill. Only the executor changes statuses.
- When adding a new task that consumes a contract defined by an already-`done` task, the new task must `depends_on:` that done task. The done task's status doesn't exempt it from H9 — sequencing rules apply for plan-coherence reasons (so a future re-execution or a reader of the plan can see the dependency). When adding a new contract-defining task, check whether existing `pending`/`ready` consumer tasks should now `depends_on:` it; if yes, mutate their `depends_on:` to include the new definer (allowed because they are `pending`/`ready`, not `done`).
- H10 (missing-producer) is satisfied by ANY producer in the plan, including
  `done`/`running` tasks — a member defined by an immutable task is a valid
  producer. When adding a consumer of a capability, the producing task need not
  be `pending`; it only needs to exist and define the member. If no task defines
  it, add the producer (a new `pending` task) rather than the consumer alone.

## Plans with checkpoint waves

Only for a plan whose tasks carry `wave:` (`../writing-dag-plans/plan-format.md` §Checkpoint waves). For any other plan, nothing below applies.

- **A task added after gate 2** gets `added_after_audit: true` in its YAML block, and a `wave:`. Once the plan has an audit record, any added task counts; in practice that is any add once execution has started. The field marks it for the scoped audit (`auditing-artifacts` §Scoped audit of added tasks), which changes it to `audited`.
- **It must reach its wave's gate** (rule 18d): give it a dependant on the path to its wave's checkpoint or final gate. Running `sh ../writing-dag-plans/plan-state waves <copy>` after the edit adds the missing barrier edges. It refuses (exit 2) when the edge would go on a task that is not `pending` or `ready`, for example a checkpoint already `done`: that wave has been cut, so add the task to a later wave instead.
- **A task that waits longer than its dependencies require** needs a `wave_reason:` (rule 18e).
- **A checkpoint whose cut was refused** (`wave-cut cut` exit 1) may have the paths it named added to its own `files:`, while it is `running`, or `done` with no `cut_sha:`. It is the one edit allowed on a task in an immutable status, and only this one: add paths, change nothing else. It is safe because the checkpoint's implementer has finished (the cut runs after its review passes), and every task in its wave is upstream of it, so a new path makes no file-scope conflict within the wave; a later-wave task holding the same path is downstream of it. Without it the run cannot go on: the check reads every commit since the previous cut, so a revert does not clear it.
- **Undoing work from a wave already merged** to the target branch is its own small merge request on the target, opened by the host's process, not a revert task added to a later wave. A later wave's merge request lands as new work: a reviewer reads the revert mixed in with unrelated changes, and anything the host keeps about reverts on the target (a record of what was rolled back, a rule that lowers trust in an area after a revert) never sees it, because it arrives inside a merge or a squash titled for the wave. A revert task is still right for work in a wave not yet merged: its rollback ships in the same merge request as the work.
- Never edit `cut_sha:` or `wave_base:`. They record what the executor has already done, like `base_sha:`.

`plan-state check` on the copy (step 5) runs rule 18 with the rest, so a violation refuses the update.

## Example refusals

```
✗ Refused: Cannot modify task-2 (status: running)
   An implementer subagent is currently executing this task.
   Wait for it to complete (or fail), then update if still needed.

✗ Refused: Cannot widen task-4's files: to include src/auth.ts
   task-7 (status: pending) already declares src/auth.ts and has no
   dependency path to/from task-4. Either:
     a. Add `depends_on: [task-4]` to task-7 (or vice versa), or
     b. Choose a different file scope for task-4.

✗ Refused: Cannot remove task-1 (status: done)
   This task already shipped. To remove its work from the codebase,
   author a new revert task; do not edit the historical plan.
   (If its wave is already merged, roll it back on the target in its
   own merge request instead: see §Plans with checkpoint waves.)

✗ Refused: Cannot modify task-3.model_hint (status: running)
   An implementer subagent is currently executing this task at its
   originally-resolved tier. Wait for completion (or BLOCKED), then
   the BLOCKED-retry ladder will pick up the new value if you've
   updated it by then.
```
