---
name: writing-dag-plans
description: Use when you have a spec/requirements for a multi-task implementation and want to author a DAG-aware execution plan with explicit per-task `depends_on` and `files` declarations. Pairs with `executing-dag-plans` for continuous parallel subagent execution. Invoke after `superpowers:brainstorming` produces a spec; do NOT use this for single-task work or when serial execution via `superpowers:writing-plans` is sufficient. When a spec fans out into multiple independently-executed plans, author a superspec-charter first, then use this skill per child plan (see the fan-out checkpoint).
---

# Writing DAG Plans

Author an execution plan that explicitly encodes which tasks can run in parallel and which must serialize. The output is a markdown file that `executing-dag-plans` can dispatch against — multiple implementer subagents in flight simultaneously, dependencies serializing where they must.

## When to use

- Multi-task work where >=2 tasks are genuinely independent (different subsystems, different files).
- A spec from `superpowers:brainstorming` is in hand or available.
- You want continuous parallel dispatch during execution.

## When NOT to use

- Single-task work — overkill.
- All tasks must be sequential (each depends on the previous) — `superpowers:writing-plans` is simpler.
- You don't yet know the spec — go brainstorm first.

## First: the fan-out checkpoint (do this before decomposing)

Authoring ONE DAG plan is correct only when the spec is one deliverable. Many
specs fan out into **multiple independently-executed plans** — separate review
cadences and lifecycles, a hard build-order gate between them, and shared
invariants/contracts that no single plan owns. Cramming those into one DAG buries
the parallelism and orphans the cross-plan invariants.

**Decide explicitly, every time:** does this spec fan out into ~3+ interlocking
pieces with separable review/lifecycles (e.g. a shared library + its first
consumer; a core engine + N adapters)?

- **No** → one deliverable → author one DAG plan (continue below).
- **Yes** → author a **thin superspec charter first**, then a child plan per piece:
  1. Write the superspec charter from the `./superspec-charter.md` template, as a
     *delivery* charter (`charter_kind: delivery`). It owns ONLY the connective
     tissue no child plan can: the cross-plan **contract surface** (shared
     types/enums/tokens, each with one owning child), the **shared invariants**
     every child must uphold, and the **build-order gate** between children. Run
     `sh ./plan-state charter <charter>`: it checks that every dependency names a
     child or a contract, that every contract has one owning child, and that the
     children have no cycle. Fix anything it prints before writing child plans.
     (A *design* charter is the other kind: written during design, before any
     spec, by `/parallel-dag-execution:charter`. If one already exists for this
     work, use it instead of writing a new one.)
  2. Run THIS skill once per child plan, passing the superspec charter as shared
     context. Give each child plan `parent:` (the charter's path) and `child:`
     (its id in the charter), and fill that child's `plan` cell in the charter. Each child task's acceptance criteria must **inline the actual
     requirement** (the invariant text, the concrete contract), citing the
     superspec charter section as provenance ("per superspec charter §3 I2: …") —
     never a bare pointer. The executor's spec/quality reviewers treat the task
     body AS the binding spec and never see the superspec charter, so a bare
     "upholds superspec charter §3 I2" is unverifiable at review time.
  3. Run children in parallel where the contracts allow: a child starts when the
     contracts it consumes have merged.

Judgment, not a hard gate — a two-piece spec with no shared invariants may not
need a superspec charter. But make the call here, instead of defaulting to one plan.

"Superspec charter" is always written in full. A bare "charter" in this plugin
means the repo's own rules (`CLAUDE.md`, convention docs, `.claude/audit-charter.md`),
which the audit lenses and the executor's dispatch prompts read. That is a
different document.

## Two reference docs you MUST read first

- **`./plan-format.md`** — canonical *structural* contract: top-of-file layout, per-task frontmatter schema (`id`, `depends_on`, `files`, `status`, `model_hint`, `spec_reviewer_hint`, `quality_reviewer_hint`, `single_threaded`, `is_wiring_task`, `review_mode`), plan-level defaults (`default_model_hint`, `default_spec_reviewer_hint`, `default_quality_reviewer_hint`, `default_review_mode`), §Tier resolution, §Review-mode resolution, status semantics, structural validation rules, mermaid block spec, ASCII tree spec.
- **`./plan-quality.md`** — canonical *decomposition-quality* contract: hard rules (H1-H11, refuse on violation) and soft heuristics (S1-S18, warn and confirm). Enforces DRY, Single Responsibility per task, Separation of Concerns, best-practice signals, and — S12-S15 — whether each acceptance criterion can actually **fail**.

Every plan you author must pass BOTH structural validation AND quality validation. Structural validation catches "the file is malformed"; quality validation catches "the decomposition is sloppy."

## Process

```dot
digraph writing_dag_plans {
    "Fan-out checkpoint" [shape=diamond];
    "Author superspec charter, run this skill per child" [shape=box];
    "Read spec" [shape=box];
    "Decompose into tasks" [shape=box];
    "For each task: elicit files: scope" [shape=box];
    "Build dependency edges" [shape=box];
    "Detect file-scope conflicts" [shape=diamond];
    "Inject serializing depends_on edges" [shape=box];
    "Validate DAG (cycles, undefined deps, required fields)" [shape=box];
    "Render mermaid block" [shape=box];
    "Render ASCII tree to terminal" [shape=box];
    "Write plan file" [shape=box];
    "Done — handoff to executing-dag-plans" [shape=doublecircle];

    "Fan-out checkpoint" -> "Author superspec charter, run this skill per child" [label="fans out (~3+ pieces)"];
    "Fan-out checkpoint" -> "Read spec" [label="one deliverable"];
    "Read spec" -> "Decompose into tasks";
    "Decompose into tasks" -> "For each task: elicit files: scope";
    "For each task: elicit files: scope" -> "Grep for symbol consumers" [label="contract-changing task"];
    "Grep for symbol consumers" [shape=box];
    "Grep for symbol consumers" -> "Build dependency edges";
    "Build dependency edges" -> "Detect file-scope conflicts";
    "Identify contract surface" [shape=box];
    "Detect file-scope conflicts" -> "Inject serializing depends_on edges" [label="conflicts found"];
    "Detect file-scope conflicts" -> "Identify contract surface" [label="clean"];
    "Inject serializing depends_on edges" -> "Detect file-scope conflicts" [label="re-check"];
    "Identify contract surface" -> "Validate DAG (cycles, undefined deps, required fields)";
    "Validate DAG (cycles, undefined deps, required fields)" -> "Run quality validation (plan-quality.md)";
    "Run quality validation (plan-quality.md)" [shape=box];
    "Run quality validation (plan-quality.md)" -> "Render mermaid block";
    "Render mermaid block" -> "Render ASCII tree to terminal";
    "Render ASCII tree to terminal" -> "Write plan file";
    "Write plan file" -> "Done — handoff to executing-dag-plans";
}
```

### Step-by-step

> **Before step 1:** clear the [fan-out checkpoint](#first-the-fan-out-checkpoint-do-this-before-decomposing). If the spec fans out into multiple independently-executed plans, author the superspec charter and run this skill once per child; the steps below then apply to each child plan. Otherwise continue straight through.

1. **Read the spec.** Either invoked from a brainstorming session (spec content is in conversation context) or from a file (read it).

2. **Decompose into tasks** using the same heuristics as `superpowers:writing-plans`:
   - Each task is a unit of work with clear acceptance criteria.
   - Tasks are independently reviewable.
   - 1 task ≠ 1 file necessarily — but a task should have a focused, declarable file scope.

3. **For each task, elicit `files:` scope.** This is the load-bearing step. Ask the user (or reason from the spec) which files this task will create or modify. Be specific — paths, not directories. If the user is unsure, that signals the task is too vague and should be decomposed further.

3.5. **Grep for symbol consumers when a task changes a contract.** If a task
modifies a public symbol (schema_version literal, exported type, parameter
name, baseline-set constant, etc.), every test or consumer asserting against
the old contract becomes test cascade fallout. Include each match in either
this task's `files:` list OR a sibling task with explicit `depends_on:`
ordering. Concrete pre-check:

   ```bash
   # For each symbol the task will change:
   grep -rn <symbol-name> src/ tests/
   ```

Skipping this produces mid-flight cleanup tasks: implementers correctly
stop at scope boundaries when they hit out-of-scope failures, the controller
files a cleanup task, the cleanup itself misses more files (Round 2), and
the cycle repeats. Three rounds isn't uncommon for symbol bumps that
permeate test fixtures. Pre-DAG grep kills the entire failure mode.

3.6. **Name the tests that prove each task.** For each acceptance criterion a test can check, add a `tests:` entry to the task's YAML block: `<file> :: <case>`, where `<file>` is the suite file (it must be in the task's `files:`) and `<case>` is the name the task's new case will print, exactly. Block form only, one entry per `  - ` line. The executor's `verify-tests` checks each named case from committed work: red before the task's change, green after. "Before" runs the task's final test file against the old code, so name only cases that fail on the old code. A new case that would already pass there (a regression guard, a check that a valid input stays valid) is labelled `not-red` and fails the task: keep it in the suite and out of `tests:` (see `plan-format.md` §Named tests). A name must be unique in its file. If the suite already prints a case by that name (this repo's suites repeat `exit 0`), pick another name or make renaming the existing case part of the task. Criteria that cannot be tests stay prose; S17 warns about a test-like criterion left without an entry.

4. **Build dependency edges.** Two sources:
   - **Logical:** task B requires task A's output (e.g., B uses a function A defined). User-declared.
   - **File-scope:** any two tasks sharing a `files:` entry MUST have a directed path between them. If the user-declared `depends_on:` doesn't already provide one, inject a serializing edge yourself.

5. **Detect file-scope conflicts.** For every pair of tasks sharing any file:
   - If they're connected by `depends_on:` (transitive path), fine — they serialize.
   - If not, this is a planner-level conflict. Either:
     a. Ask the user which task should depend on which, then add the edge.
     b. Suggest splitting one task's scope so they no longer share files.
   - Loop until the validation passes.

6. **Run structural validation** per `plan-format.md` rules 1-8, 11-12:
   - Unique ids.
   - No cycles (DFS-based check).
   - All `depends_on:` references resolve to existing task ids.
   - Required fields present per task.
   - File-disjoint parallel branches.
   - Immutable history (only relevant for updates — N/A for fresh authoring).
   - Per-task hint enum: `model_hint`, `spec_reviewer_hint`, `quality_reviewer_hint` must be `cheap | standard | opus` when present.
   - Plan-level default enum: `default_model_hint`, `default_spec_reviewer_hint`, `default_quality_reviewer_hint` must be `cheap | standard | opus` when present.
   - Plan-level key resolution: `spec:`, when present, MUST resolve to a readable
     single file, not a directory — refuse, naming the field and the offending
     path. `default_implementer`, when present, MUST be a non-empty string; the
     executor pre-flight resolves it against the agent registry.
   - `implementation:`, when present, is `full` (rule 14).

   Run these checks with `./plan-state`, not by hand. Write the draft next to its
   final path as `<plan>.draft.md`, run `sh ./plan-state render <draft>` (it adds the
   mermaid block), then `sh ./plan-state check <draft>`. It prints one line per
   violation and covers every rule above except immutable history. If it prints
   anything, fix the draft or refuse; the final path is written only in step 11.

   Then run `sh ./plan-state preflight <draft>`. It reads every task's text (all are
   `pending` in a draft) for path defects: P1 a path the text says to edit that is not
   in the task's `files:`, P2 a missing path another task creates with no dependency
   path to it, P3 a missing path no task creates or a line citation past the end of its
   file, P4 a path that a task able to run at the same time changes. An error (exit 1)
   refuses the draft, as a `check` violation does: fix it and run both again. Lines
   marked `warning:` join step 7's soft-heuristic warnings under the same "save anyway?
   (y/N)" prompt.

   Preflight reads every path-like word in a task's code blocks as a citation. When a block
   is test data, such as a fixture whose made-up paths must not exist, add the word
   `fixture` to its info string (` ```bash fixture `) and preflight skips the block. Use it
   only for data: a real path in a fixture block goes unchecked.

   Any failure → refuse, explain, exit. Do NOT write the file.

6.5. **Identify contract surface.** Walk each task's `## Implementation` block and extract defined contract symbols (interfaces, types, exported function signatures, schema definitions) per the H9 detection patterns in `plan-quality.md`. For each consumer task, identify which other tasks define symbols it imports or references. If any consumer task references a contract from a non-dependency, surface as a planner-level decision: either add the `depends_on:` edge or refactor to remove the cross-task reference. Loop until clean. (This is the planner-side mirror of H9 — catch the issue before it becomes a refusal at validation time.) Note: capabilities referenced only in prose or acceptance criteria — not in code blocks — are not visible to this symbol-walk; H10 (missing-producer index) and the step-8 prose-consumption sweep together cover that blind spot.

6.6. **Optional plan-level tier prompt.** After the plan is structurally valid, scan every task's title, body, and `files:` for complexity signals to decide whether to suggest a plan-level reviewer default.

   **Mechanical signals** (a task is mechanical if ANY of the following apply):
   - Title or body matches (case-insensitive) `\b(rename|format|move|copy|extract|inline|docs?[-_]only|test[-_]data|fixture[-_]only)\b`
   - Every entry in `files:` matches at least one of: `**/*.md`, `**/test/fixtures/**`, `**/tests/data/**`, `**/CHANGELOG*`, `**/README*`

   **Novelty signals** (a task is novel if ANY of the following apply):
   - Body matches (case-insensitive) `\b(algorithm|protocol|state machine|consensus|concurrency|race|lock|transaction|cryptograph|atomicity)\b`
   - Body contains a `## Why this abstraction` heading
   - Any entry in `files:` matches one of: `**/auth/**`, `**/security/**`, `**/crypto/**`, `**/payments/**`, `**/session*`

   Compute `mechanical_pct` = (number of mechanical tasks / total tasks) × 100, and `novelty_pct` = (number of novel tasks / total tasks) × 100.

   **Decision rule:**
   - If `mechanical_pct > 70%` AND `novelty_pct < 10%`: prompt the author — *"Most tasks in this plan look mechanical. Set plan-level reviewer default to `default_spec_reviewer_hint: cheap`? (y/N — default N)"*. Author confirms or skips; do NOT auto-write plan-level defaults silently.
   - Otherwise: skip the prompt. S9 in `plan-quality.md` handles per-task tier suggestions during quality validation (step 7).

   **Constraints:**
   - The skill never auto-writes plan-level defaults silently. Author confirms or skips.
   - Does not prompt per-task during decomposition — tier choice is a low-priority field.

7. **Run quality validation** per `plan-quality.md`:
   - Hard rules H1-H11 (compound titles, single acceptance group, single subsystem in `files:`, acceptance criteria present, no anti-pattern phrases, consistent id naming, `## Implementation` subsection presence, import resolution, contract-sequencing, missing-producer index, bare-spec-pointer). Any failure → refuse, name the rule + task + fix, exit.
   - Soft heuristics S1-S18 (DRY across siblings, oversized tasks, undersized stubs, vague criteria, overly linear DAGs, premature abstraction signals, test-helper hoisting, contract co-location, tier-complexity mismatch, review-mode sense-check, unanchored cross-cut contract, **crash-passing absence criterion, tautological criterion, quantifier mismatch, diff-property criterion, rendered-output change with no verification owner, test-like criterion with no named test, prompt reads an input its reader is never given**). Collect as warnings.
   - S12-S15 are the acceptance-criteria falsifiability set. H4 only checks that criteria *exist*; these ask whether they can **fail**. They are the cheapest place to catch the defect class that most often survives into rework, so do not skip them on the grounds that a lens will find it later — a rule here runs free, a `verifiability` lens dispatch does not.

8. **Decomposition-principles audit (LLM-judgment pass).** Re-read the full plan with fresh eyes and check it against the seven principles below. This step is judgment-driven — the mechanical rules in step 7 catch structural violations; this step catches *holistic* decomposition smells across the whole plan. Surface concerns as warnings (not refusals); the user confirms or revises.

   - **DRY across the whole plan.** Beyond S1's sibling-pair check: does any abstraction repeat across non-sibling tasks? Are there hidden shared assumptions (test helpers, mock factories, fixture data) that no task explicitly owns?
   - **Single Responsibility per task** (stricter than H2). Does any task bundle multiple distinct action paths or concerns under one acceptance group? If so, would splitting unlock parallelism, or is the bundling defensible by codebase convention? Flag the trade-off; do not auto-split.
   - **Separation of Concerns across files.** Does any task touch raw I/O (`fs.readFile`, `fs.writeFile`, `db.query`, network calls) when there's a store/repository/client abstraction in the plan that should mediate? Surface as a layering smell with the suggested fix (e.g., "have task X go through ClaimsStore instead of direct fs").
   - **Repo-convention adherence.** Check each task against the repo's own convention
     docs and the per-layer named reference implementation (e.g. "mirror `haul/events.ts`",
     "shape of `integrations/` not `miller-paving/`") — not a blanket "industry standard"
     or a generic "see haul". Pin the reference per layer, because the reference itself
     varies across layers.
   - **Contract clarity.** Beyond H9/S8: are there contracts that *should* exist but don't? E.g., two tasks both define a `User` type independently — they should share one. Surface as a decomposition concern with the suggested fix (add a contracts-defining task that both depend on).
   - **Prose-consumption closure.** For every capability referenced only in a task's
     prose or acceptance criteria (never in a code block — those are H10's domain),
     name the task that produces it. Flag any consumed capability with no producer in
     the consumer's `depends_on`. This is the semantic half H10's static index cannot
     see; partition by consumption site so the two never double-report.
   - **Elided-sibling completeness.** When a task's `## Implementation` elides siblings
     ("the other three follow the same shape", trailing "etc.", or "per §X" standing in
     for content), enumerate the implied siblings and confirm each one exists AND
     satisfies H11 (carries an inlined fragment or a countable checksum). "It exists"
     must not pass on a hollow stub — the elided sibling needs verifiable content, not
     just a file.

   Output format: same as soft heuristics — list with principle, affected task ids, specific concern, suggested fix. After the list (combined with step 7's soft warnings if any): "save anyway? (y/N)" — default N.

9. **Render the mermaid block.** Per `plan-format.md`. Status defaults to `pending` for newly authored plans (no class applied). Status-driven coloring kicks in on update or during execution. `plan-state render <draft>` draws it; run it again if the draft changed after step 6.

10. **Render the ASCII tree to terminal** with `plan-state tree <draft>`. Print before writing the file so the user can sanity-check shape.

11. **Write the plan file** to `docs/superpowers/plans/YYYY-MM-DD-<topic>-dag.md` (override per project preference) by moving the checked draft there. The mermaid block goes at the top, followed by `## Context`, `## Tasks`, then the task blocks. Emit `spec:` in the frontmatter automatically, set to the path of the spec this skill was invoked from (step 1) — the author does not opt in explicitly. If the skill was invoked from conversational context with no file path (no spec file to point at), omit `spec:` entirely: its absence is not an error for a plan authored without one, and existing plans without the key keep working unchanged.

12. **Hand off** to `executing-dag-plans` (don't invoke it automatically — the user should review the plan first).

## Checkpoint waves (opt-in)

A plan runs on one branch and ships as one merge request, so review can't start until every task is done. Checkpoint waves cut one plan, under one gate 2, into 2 to 4 merge requests while it runs. Format, fields and rule 18 are in `plan-format.md` §Checkpoint waves. Leave it off unless the plan clearly benefits: two trial plans showed the mechanics hold (no unclean cuts, at most one merge-back conflict, one gate 2 each), but they did not show faster delivery, and every checkpoint costs a full gate run.

**When to use it.** Plans of 20 or more tasks where wave 1 can be in review while wave 2 still runs. Not for splitting a program into several plans; charters already do that.

**Watch for:** an early task that changes behaviour before its consumer lands in a later wave. The dependency graph won't catch it, because the consumer depends on the producer, not the other way round: wave 1 then merges a behaviour change with nothing using it, or with an old caller it breaks. Keep such a producer in the same wave as its consumer, or make wave 1 leave the old behaviour in place.

**How to assign tasks to waves.**
1. Draw the whole graph first, as for any plan.
2. Choose the cut points: a wave must build, pass its tests and leave the target branch working on its own.
3. Give every task `wave: N`. Add one checkpoint task per wave but the last (`checkpoint: true`) and one final gate task (`final_gate: true`) in the last wave. Set `target_branch:` in the frontmatter.
4. Give every task that waits longer than its dependencies require a `wave_reason:` (rule 18e). Every root of a later wave is one.
5. Run `sh ./plan-state waves <draft>`. It writes the barrier edges into `depends_on:`. Then run `check` as in step 6.

**A checkpoint task's body.** It runs the wave's gate and writes only its own record (its `files:` is that record, for example `docs/gates/wave-1.md`). Its acceptance criteria carry these rules, because its implementer and reviewers see only the task text:
- Compare named failures at the wave's tip against the base, not just exit codes. A suite that failed before and still fails with the same names is not a new failure. A new name failing is.
- Cover every project the wave affects, not only those it edited: anything that builds against, imports or tests the changed files.
- The first base is the previous cut (`wave_base` for wave 1). Once a merge-back or a target-branch merge lands on the plan branch, the base becomes the newest target-branch commit on the plan branch, with the base results rebuilt there. The clean-cut check still starts from the previous cut.
- A long gate runs detached (in the background) and can be resumed: it writes its progress to its record, so a restarted task carries on and does not start again.
- When the wave's merge request is opened and the target branch hasn't moved since the gate ran, the gate is not run again.
- Review fixes count only when the gate's own evidence at the final head accepts them. A note that just points to CI doesn't.

Tasks added after gate 2 get a scoped audit (`auditing-artifacts` §Scoped audit of added tasks).

## Hard rules

- Every task MUST have `id`, `depends_on`, `files`, `status: pending`.
- Refuse to save the plan if any validation rule fails. Show the user the specific violation.
- Empty `files:` is rejected unless `single_threaded: true`.
- Do not fabricate file paths — if you can't determine a task's file scope, ask.
- The mermaid block at the top of the plan file is the authoritative visualization. Regenerate from scratch on every save — never edit it incrementally.

## Anti-patterns

- ❌ Inferring `files:` from task title alone — produces hallucinated paths. Ask or read the spec carefully.
- ❌ Putting `depends_on:` edges only on "logical" deps and ignoring file overlap — produces silent corruption at execution time.
- ❌ Hand-editing the mermaid block — it gets regenerated, your edits will be lost.
- ❌ Letting two tasks share an entry in `files:` without a `depends_on:` path — the executor's tripwire will fire and halt the run.
- ❌ Burying type definitions inside business-logic files when the codebase has a dedicated `contracts/` or `types/` dir — produces silent drift between two parallel implementers' invented type shapes.
- ❌ Assigning `files:` scope to a task that changes a symbol without
  first grep'ing for that symbol's consumers — produces N-hop cascade
  fixup rounds at execution time.

## Example output

See `./plan-format.md` for a worked example skeleton.
