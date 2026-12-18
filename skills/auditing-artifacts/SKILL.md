---
name: auditing-artifacts
description: Use to audit a spec before planning, or a DAG plan before execution, by fanning out independent single-concern lenses in parallel and reconciling their findings into one verdict. Invoke at either gate of the pipeline — after a spec is written (gate 1) and after `writing-dag-plans` produces a plan (gate 2). Do NOT use it to review completed code against a spec; that is `dag-spec-reviewer` / `dag-quality-reviewer` during execution.
---

# Auditing specs and DAG plans

Audit an artifact by dispatching several **independent single-concern lenses**
concurrently, then reconciling their findings into one severity-classified set and
a ready/not-ready verdict.

```
                 ┌── lens 1 ──┐
   artifact ─────┼── lens 2 ──┼──► reconciler ──► verdict + classified findings
   + charter     ├── lens 3 ──┤
                 ├── … ───────┤
                 └── lens N ──┘
      (parallel, independent, each blind to the others)
```

## Why parallel, and why a reconciler

A broad "audit this" prompt draws **one** sample of which concern the auditor
happens to look hardest at. Which one is luck — so a later round finds real
material because it is a *new draw*, not a deeper look. Worse, each serial round
reads the artifact **as fixed by the previous round**, so the fresh-context
independence that makes auditing work decays with every round.

Parallel lenses convert that luck into coverage while keeping independence
maximal. The reconciler then resolves interacting findings **jointly**, which is
what stops a fix for finding A from becoming finding B next round.

## The two gates

```
brainstorm → spec → [gate 1: audit-spec] → writing-dag-plans → [gate 2: audit-plan] → executing-dag-plans
```

Gate 1 asks *is this spec sound and complete?* Gate 2 asks *does this plan honor
the approved spec, and will it execute safely?*

**Gate 2 may not reopen gate 1.** The spec is frozen once planning starts. Letting
the plan audit re-litigate spec design is a duplicated round and the most
expensive failure mode of a two-gate pipeline.

## Reference docs

- **`./lenses-spec.md`** — the 6 spec lenses, each with its concern, prompt
  fragment, and default tier.
- **`./lenses-plan.md`** — the 8 plan lenses, same.
- **`./resolve-declared-paths`** — path pre-pass helper; run once in step 2.6, its
  tables passed verbatim to every lens and to the reconciler.
- **`./audit-stats`** — counts, per lens, the blocking findings it reported and those
  it caught alone, across every `reconciliation.md` under a path. Not part of an
  audit; run it to decide which lenses earn their cost.
- **`./auditor-prompt.md`** — dispatch template for `dag-auditor`.
- **`./reconciler-prompt.md`** — dispatch template for `dag-audit-reconciler`.
- **`./audit-charter-template.md`** — optional per-repo charter file.

## Process

```dot
digraph auditing_artifacts {
    "Identify artifact + gate" [shape=box];
    "Locate charter material" [shape=box];
    "Changed since last audit?" [shape=diamond];
    "Report prior verdict, stop" [shape=box];
    "Scope lenses to diff + dependents" [shape=box];
    "Full scope" [shape=box];
    "Select lens set + resolve tiers" [shape=box];
    "Dispatch ALL lenses in ONE message" [shape=box];
    "Collect lens reports" [shape=box];
    "Dispatch reconciler" [shape=box];
    "Present verdict to user" [shape=box];
    "Record audit in artifact" [shape=box];
    "Done" [shape=doublecircle];

    "Identify artifact + gate" -> "Locate charter material";
    "Locate charter material" -> "Changed since last audit?";
    "Changed since last audit?" -> "Report prior verdict, stop" [label="no"];
    "Changed since last audit?" -> "Scope lenses to diff + dependents" [label="yes, prior audit exists"];
    "Changed since last audit?" -> "Full scope" [label="no prior audit"];
    "Scope lenses to diff + dependents" -> "Select lens set + resolve tiers";
    "Full scope" -> "Select lens set + resolve tiers";
    "Select lens set + resolve tiers" -> "Dispatch ALL lenses in ONE message";
    "Dispatch ALL lenses in ONE message" -> "Collect lens reports";
    "Collect lens reports" -> "Dispatch reconciler";
    "Dispatch reconciler" -> "Present verdict to user";
    "Present verdict to user" -> "Record audit in artifact";
    "Record audit in artifact" -> "Done";
}
```

### Step-by-step

1. **Identify the artifact and the gate.** A spec (gate 1) or a DAG plan (gate 2).
   For gate 2, locate the parent spec — if it cannot be found, say so and audit
   coverage against what the plan claims to deliver, noting the limitation.

   **If the artifact is a test fixture, run read-only: skip steps 6 and 9.** A
   fixture under `tests/fixtures/**` (or carrying a `FIXTURE:` header comment) is
   the thing under test. Writing an `## Audit record` into it rewrites the input —
   and some fixtures deliberately have one, to exercise step 3's short-circuit,
   while others deliberately do not. Dropping a `.audit/` tree into the fixture
   directory is likewise noise in the test tree. Report the verdict to the user and
   stop; keep the lens reports in the conversation instead of on disk.

   This matters because running the fixtures is how anyone smoke-tests this skill,
   so the default path must not corrupt them.

2. **Locate charter material.** Root and nested `CLAUDE.md`/`AGENTS.md`, the
   convention/boundary docs they point to, and `.claude/audit-charter.md` if
   present. Pass the list of paths to every lens; do not summarize it for them —
   they read it themselves. ("Charter" in this skill always means this repo
   material. The superspec charter from `writing-dag-plans` is a different
   document; when it matters to an audit it is passed as a downstream or parent
   artifact, by its full name.)

2.5. **Locate downstream artifacts, and pass them to every lens.** An artifact is
   rarely audited in isolation — work may already be planned or landed. Find:

   - **Plans that consume this spec.** Do not assume one-spec-one-plan: a spec's
     tasks are often folded into a pre-existing plan under a different name.
     Search the plans directory for the spec's own task ids and symbols, not just
     for its filename.
   - **Task statuses** in any plan found — `done` / `running` / `pending`.
   - **Commits since the artifact was authored** that touch the files it names.

   Pass all of this to every lens. **This is not optional context — omitting it
   produces confident false blockers.** A lens reasoning from spec text alone will
   report a defect that a downstream plan already states correctly, or that landed
   code already solved, and will do so with the same confidence as a real finding.
   Observed: three of five proposed BLOCKING findings on a partly-implemented spec
   were exactly this, including two lenses converging on one — because they shared
   the blind spot rather than confirming each other.

   The rule the lenses apply: **a spec-text defect that a downstream artifact
   already states correctly is STALE or DEFERRED, never BLOCKING** — nothing will
   be built wrong. It is still worth reporting as a provenance correction.

2.6. **Resolve declared paths before dispatching.** Run
   `./resolve-declared-paths <artifact> <repo-root> <charter-paths...>` once and
   pass its tables verbatim to every lens. This replaces N private resolutions
   with one shared one, before any lens runs — today every lens independently
   globs, greps and stats the same handful of paths, roughly 20–40 redundant
   tool calls per audit and N private inferences where one shared resolution
   would do.

   If the helper cannot run, say so explicitly to every lens — "path pre-pass did
   not run" — rather than omitting the block. A lens told nothing assumes nothing.

3. **Check for a prior audit.** Look for an `## Audit record` section in the
   artifact. **It is an append-only log — one entry per audit, newest last — and an
   entry may carry no verdict** (a placeholder written when the artifact changed but
   has not been re-audited, e.g. `lenses: none — NOT YET RE-AUDITED`).

   So compare against **the most recent entry that carries a verdict**, not simply the
   most recent entry. The `rev` on a verdict-less entry records *what the artifact was
   when someone noted it needed re-auditing* — it is not something you can
   short-circuit on. Matching it means "nothing has changed since that note", which is
   not the same as "there is a prior verdict for this content".

   Recompute the **normalized hash** defined in step 9 — excluding the record section,
   trailing blanks stripped — and compare it to that entry's `rev`.
   Comparing the whole file, or `git`-diffing against the recorded SHA, always
   reports "changed" because the record is itself a change; that silently disables
   this entire step.

   **A mismatch is not proof the artifact changed.** Before scoping a re-audit to a
   diff, rule out a line-ending rewrite: `git check-attr text eol -- <artifact>`. If
   `eol` is unspecified, the file may have been translated on checkout and every hash
   moved without a word of the content changing. Confirm against the diff itself
   (`git diff --stat`) rather than trusting the hash alone, and say which you relied
   on. Treating a translated file as "changed" costs a full fan-out for nothing.
   - Unchanged since the recorded revision → report that verdict and stop. Do not
     re-run.
   - Changed → **diff-scoped re-audit**: pass each lens the diff plus the sections
     depending on it, *and* the prior finding set so nothing already resolved or
     already accepted as DEFERRED is re-reported.
   - No prior audit → full scope.
   - `--full` overrides and forces a whole-artifact re-audit.

4. **Select the lens set and resolve tiers.**

   **First pass:** all lenses from the matching catalog, unless the user named a subset.

   **Re-audit: scope the lens SET to the diff, not just each lens's input.** Step 3
   narrows what a lens reads; this narrows *which lenses run at all*. For each lens ask:
   **could this diff have changed anything my concern covers?** If not, it does not run —
   carry its prior verdict forward in the audit record instead, marked `carried`.
   A diff matching several rows re-runs the **union** of their lenses.

   | Diff touched | Lenses that must re-run |
   |---|---|
   | acceptance criteria only | `verifiability`, `coherence` |
   | a requirement's wording or an AC's precision | `ambiguity`, `verifiability`, `coherence` |
   | task bodies / added tasks | `coverage`, `context-sufficiency`, `grounding`, `coherence` |
   | `depends_on`, `files:`, task ids | `dag-integrity`, `coherence` |
   | a `file:line` citation or a named symbol | `grounding` |
   | a convention/enforcement claim | `charter`, `grounding` |

   `coherence` re-runs on almost any edit — that is correct, it is the lens that catches
   a fix contradicting an untouched section, which is the failure mode re-audits exist
   for. A typical round 2 is **2–3 lenses, not the whole set (8 at gate 2, 6 at gate
   1).** Running the whole set on a two-section diff is the cost the two-gate design
   was supposed to remove, and it is what the omission of this step was producing.

   **Convergence — stop drawing.** A re-audit round whose findings are all DEFERRED, or
   all outside the diff, means the artifact has converged: record READY and stop. Do
   **not** run another round to see if a new draw turns something up. A fresh draw on
   settled text will always find *something*, and that is the unbounded-criterion failure
   this skill's own anti-patterns warn about — arriving one layer up, as round count.

   Tier defaults come from the catalog; resolve to a model the same way the executor does.

   **Never narrow the set yourself.** Do not infer that a lens "isn't needed here" —
   that judgement fails silently, and a lens you skip produces no evidence that it was
   skipped. Narrowing is the author's call, made explicitly. What you owe them is the
   information to make it, below.

   ### What a gate-2 lens adds over `writing-dag-plans`' own validation

   A plan authored by `writing-dag-plans` has already passed H1–H11, S1–S18, structural
   validation, and its step-8 decomposition audit. Those overlap the plan lenses
   unevenly, so an author narrowing the set should know which lenses are genuinely
   additive:

   | Lens | Already covered by plan-quality? | Additive? |
   |---|---|---|
   | `coverage` | **S16 only**, and only for rendered-surface verification ownership. Nothing maps spec requirements to tasks in general. | **Largely additive** |
   | `coherence` | **Nothing.** No rule compares a task's `## Implementation` sketch against its own ACs. | **Fully** |
   | `ambiguity` | **Nothing at gate 2.** S12–S15 grade an AC's falsifiability, not a requirement's. | **Fully** |
   | `grounding` | Step 3.5's symbol-consumer grep; "do not fabricate file paths". | **Mostly** |
   | `verifiability` | H4 (an AC *exists*), S4 (vague), and **S12–S15** — the falsifiability set: crash-passing absence, tautology, quantifier mismatch, diff-property. Those are the four *recurring* shapes. | Partly — for **novel** unfalsifiability the rules do not pattern-match: a spy blind to the real mechanism, an assertion a normalizing library defeats, a DOM binding left unpinned, a gate that reports success after its checker died |
   | `charter` | Step 8's repo-convention pass, incl. the named per-layer reference implementation. | Partly |
   | `context-sufficiency` | H11 **is** the bare-spec-pointer rule; plus H2, S2/S3 sizing, step 8's elided-sibling completeness, and S18 for a prompt section whose input its reader never gets. | Largely covered |
   | `dag-integrity` | Structural validation (cycles, file-disjoint parallel branches) + H8 import resolution + H9 contract sequencing + H10 missing-producer index + step 5's file-scope conflict loop. | Largely covered |

   So if cost forces a subset, the top rows are where the un-checked risk lives — and
   `coverage` is first, because a plan that legitimately *selects* from a longer spec is
   exactly where a dropped requirement hides, and no rule looks. `coherence` is second
   and cheapest.

   `verifiability` moved down this table when S12–S15 landed, and that is the intended
   direction of travel: **every recurring lens finding that becomes a rule makes gate 2
   cheaper without costing coverage**, because a rule runs free in the authoring pass and
   a lens dispatch does not. When a lens keeps finding the same shape, that shape wants
   to be a rule — see `plan-quality.md` S12–S15 for the worked example.

   **One caution on reading this table.** "Largely covered" means covered *by the
   rules*, which run mechanically. It does not mean covered because the plan's author
   checked. An author validating their own decomposition is the weakest form of the
   check — it is the familiarity the fan-out exists to defeat — so do not let "I already
   looked at that" stand in for a rule that actually ran.

5. **Dispatch every lens in ONE message** so they run concurrently. This is
   load-bearing: sequential dispatch reintroduces the anchoring the design exists
   to remove. Each lens gets the artifact path, its own fragment verbatim, the
   charter paths, the repo root, (gate 2) the spec path, and **the path it must
   write its own report to** (see step 6).

   **The audit directory** is `<artifact-dir>/.audit/<artifact-basename>/` — beside
   the artifact, so the reports travel with it and a re-audit can diff against
   them. Create it before dispatching. Each lens is told to write:

   ```
   <artifact-dir>/.audit/<artifact-basename>/lens-<name>.md
   ```

   If the repo would rather not track these, add `.audit/` to `.gitignore` — the
   `## Audit record` written in step 9 is the durable summary; these are working
   artifacts.

6. **Collect the report paths — the lenses write their own files.**

   **Each lens writes its own report and returns the path plus a one-line
   verdict.** You never handle report bodies. This is not a stylistic preference:
   a lens's report already exists in the lens's context, so having the orchestrator
   write it means reproducing tens of thousands of tokens it already holds — paying
   twice for zero information, and re-introducing exactly the pressure to summarize
   that "verbatim" exists to prevent. When the lens writes it, byte-identical is
   true *by construction* rather than by discipline.

   A lens that fails, returns nothing, or returns no path is reported as a **gap** —
   never silently dropped, because a missing lens is missing coverage, not a clean
   result. Verify each promised file actually exists before continuing; a lens that
   claims a path it did not write is the same gap.

   Do not read the report bodies yourself. You have no job that requires them:
   merging is the reconciler's, and skimming them on the way through is how a
   finding gets quietly lost before the downgrade log can record it.

7. **Dispatch the reconciler** with the lens-report **paths** (not their text), the
   artifact, the repo root, and **the ground-truth tables from step 2.6**. Without
   the tables, the reconciler's downgrade rule — a lens claim that contradicts a
   resolved `EXISTS` is downgraded — references an input its reader was never
   given. One call. Do not pre-merge, pre-filter, or drop anything first —
   merging is its job, and quietly discarding a finding on the way in defeats the
   downgrade log. See `./reconciler-prompt.md` for the paths-vs-inline rule.

8. **Present the verdict** to the user: the one-line verdict, blocking findings,
   joint resolutions, contradictions, then the rest. Lead with the count.

9. **Record the audit in the artifact** — **append** an entry to `## Audit record`.
   Never rewrite or replace an earlier entry: the log is how a later pass tells a
   settled decision from a fresh one, and collapsing it to the latest verdict destroys
   the diff-scoping basis.

   ```markdown
   ## Audit record

   - **2026-07-29** · rev `<normalized-hash>` · commit `<sha>` · lenses: absence,
     ambiguity, grounding, charter, coherence, design (6/6 ran) ·
     **NOT READY — 4 blocking**
     - Deferred, accepted: <one line each>
     - Empirical unknowns opened: <list, each with its probe task>
   - **2026-07-30** · rev `<normalized-hash>` · lenses: verifiability, coherence (2/2 ran;
     carried: coverage, dag-integrity, grounding, charter, context-sufficiency,
     ambiguity — diff touched acceptance criteria only) · **READY**
   ```

   A diff-scoped round records **both** the lenses that ran and the ones `carried`, with
   the one-line reason. A carried lens is a live prior verdict, not a gap — but only if
   the record says which and why, otherwise "2/2 ran" is indistinguishable from six
   lenses silently skipped.

   State how many lenses ran out of how many dispatched — a run with an unrun lens is
   not the same evidence as a complete one, and step 3 cannot tell later.

   If you are noting that the artifact changed **without** auditing it, say so
   explicitly rather than writing a bare `rev`, so step 3 knows there is no verdict
   here to short-circuit on:

   ```markdown
   - **2026-07-30** · rev `<normalized-hash>` · lenses: none — NOT YET RE-AUDITED
   ```

   **`rev` is a hash of the artifact EXCLUDING this `## Audit record` section, with
   trailing blank lines stripped.** Not the whole file, and not a bare `git` SHA.

   This is load-bearing and the failure is silent. Writing the record *changes the
   file*, so a whole-file hash — or `git diff` against the SHA you just recorded —
   reports "changed" on the very next run, forever. The step 3 short-circuit then
   never fires, every re-audit pays for a full fan-out, and nothing errors to tell
   you. Stripping the record alone is also not enough: the blank line separating it
   from the body shifts the hash too (observed).

   ```bash
   # the value to record, and the value step 3 recomputes — must be identical
   sed '/^## Audit record$/,$d' "$ARTIFACT" \
     | sed -e :a -e '/^\n*$/{$d;N;};/\n$/ba' \
     | sha1sum | cut -c1-12
   ```

   Record a commit SHA too if the artifact is tracked, as provenance — but compare
   on the normalized hash, never on the SHA.

   **Check that git cannot rewrite the artifact's bytes, or the hash is not
   normalized at all.** A hash over content whose line endings git may translate is
   stable only until the next checkout. Before recording `rev`, confirm the artifact's
   extension is pinned:

   ```bash
   git check-attr text eol -- "$ARTIFACT"      # want: eol=lf (or crlf), not unspecified
   ```

   If `eol` is unspecified and `core.autocrlf` is on anywhere the repo is cloned — the
   Windows default — a checkout rewrites the file CRLF, every hash changes, and the
   step 3 short-circuit **silently stops firing**. Same silent-and-expensive failure as
   the self-invalidating hash above, arriving by a different route. The fix is one line
   in `.gitattributes`:

   ```
   specs/*.md text eol=lf
   ```

   Report it as an EMPIRICAL-UNKNOWN-style caveat in the record if you cannot fix it,
   naming the exact line needed — do not record a `rev` while implying it is durable.
   Observed in the wild: a repo pinning `*.sh` and `agents/*.md` to LF but not
   `specs/*.md`, on a machine where every commit warns about CRLF translation.

   This is what makes step 3 work, and what stops the next pass from re-deriving
   settled ground.

10. **Harvest charter entries from what just happened.** The charter is *grown from
    audit records*, never authored up front — an up-front charter duplicates the
    convention docs, goes stale, then contradicts the code, at which point lenses
    correctly report the contradiction and you have built a churn machine.

    After each audit, offer the author any entry this run earned:

    | What happened in this audit | Charter section it belongs in |
    |---|---|
    | A DEFERRED finding accepted for the second time | Frozen decisions |
    | The reconciler corrected a severity because enforcement was assumed, not read | Enforcement map |
    | A finding class that has now recurred across plans | Recurring bug classes |
    | A `charter`-lens complaint that a task named no reference file | Reference implementations |
    | A gate command that reported success after its checker died | Verification gotchas |

    Propose the specific lines; let the author accept or decline. Never write to
    `.claude/audit-charter.md` silently — a charter the author didn't agree to is
    one they won't maintain.

## Scoped audit of added tasks

For a plan with checkpoint waves only (`../writing-dag-plans/plan-format.md` §Checkpoint waves). Two trial plans each grew by about a third or more after gate 2, and none of the added tasks was audited. A full gate 2 over a plan half done is the wrong price, so audit only what was added: `/audit-plan <plan> --scope added`.

1. **Scope.** The tasks with `added_after_audit: true`, and the edges they change: their own `depends_on:`, the edges other tasks gained to or from them, and every task whose `files:` they share. Pass the lenses this scope as the diff, with the rest of the plan as read-only context. Done tasks are context, never findings.
2. **Lenses.** Pick them from the re-audit table in Process step 4, row by row: added tasks re-run `coverage`, `context-sufficiency`, `grounding` and `coherence`; changed `depends_on`/`files:` adds `dag-integrity`. Never fewer than that union, and the user may ask for more.
3. **Reconcile and record** as for any round: the audit record names the round as `scoped: added` and lists the task ids it covered.
4. **Mark them.** On a READY verdict, change `added_after_audit: true` to `added_after_audit: audited` on exactly the ids the record lists, then run `plan-state check`. This is the one field the audit writes on a task, and it may be on a task already `done`: it records the audit, not the task's work. On NOT READY leave the field alone; the findings go to the author like any other.

The executor prints a warning at a checkpoint for each task in the wave still marked `true`, and carries on.

## Fixing findings

Findings are the author's to fix, not this skill's. Two rules when they are fixed:

- **Apply a cluster's joint resolution as one change**, not as per-finding patches.
  The reconciler grouped them because their fixes interact.
- **A fix that materially grows the artifact** — new tasks, newly in-scope files,
  new dependency edges — is a scope change. Surface it to the user rather than
  absorbing it silently. Accretion across audit rounds is what makes each round
  generate the next.

Then re-audit — which will be diff-scoped per step 3.

**Re-audit on divergence, not on a schedule.** The trigger is a *material* change: the
artifact's decisions moved, or a downstream plan diverged from what the spec says. A
plan that selects from a spec rather than transcribing it has not diverged — specs
routinely specify more than a plan needs, and expecting a 1:1 mapping manufactures
findings.

**Know when to stop.** If the reconciler's growth line shows the blocking count holding
steady while the artifact keeps growing, the audit has started generating its own
material: round N's findings live in the text round N−1's fixes created. Some of that is
real; much of it is the artifact reaching into detail that belongs in code — how a
function behaves on a corrupt file, the exact shape of an options object. Those are
questions a test answers against something that runs. Stop auditing and go build; the
next round's findings will be cheaper to discover in code than in prose.

## Hard rules

- Lenses run in parallel, in one dispatch. Never sequentially.
- One concern per lens. Never merge two lenses to save a call.
- The reconciler assigns final severity. Lenses only propose.
- Never delete a finding. Downgrade and log it.
- Gate 2 never reopens a frozen spec decision.
- "READY, no blocking findings" is an expected, successful outcome. Report it and
  stop — do not go looking for something to justify the run.

## Anti-patterns

- ❌ Asking a lens for "DRY, SRP, SoC and best practices" alongside its concern —
  that criterion has no floor, so it always produces something and never
  terminates. It is one lens, and its findings are DEFERRED unless a concrete
  failure is named.
- ❌ Running the same broad audit twice and calling the second pass verification.
  Two draws of the same lens is not two lenses.
- ❌ Resolving a contradiction between lenses by majority. Adjudicate on evidence
  completeness, and read the code to do it.
- ❌ Re-reading the whole artifact after a partial edit — that is what reopens
  settled ground.
- ❌ Treating a lens's "no finding" as free. It is a claim; the reconciler checks
  it like any other.
