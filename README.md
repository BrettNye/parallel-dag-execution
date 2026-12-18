# parallel-dag-execution

DAG-aware planning + continuous parallel subagent execution for [Claude Code](https://claude.com/claude-code). Companion to the [superpowers](https://github.com/obra/superpowers) plugin.

## What it does

Where `superpowers:subagent-driven-development` dispatches one implementer subagent at a time per task, this plugin runs a **DAG-aware coordinator** that continuously dispatches multiple parallel subagents along the dependency graph — every task becomes ready as its upstream completes.

## Skills

- **`writing-dag-plans`** — author a plan with explicit `depends_on` and `files` per task. Enforces file-disjoint parallel branches **and contract coherence** at authoring time via a hard/soft rule set (H1–H11 / S1–S18): refuses compound tasks, missing or absent producers for consumed contracts, and bare spec-pointer acceptance criteria; warns on unanchored cross-cut interfaces and decomposition smells. **S12–S15 ask whether each acceptance criterion can actually fail** — flagging absence assertions that pass on a crash, tautologies, universal claims proved by existential assertions, and criteria that assert a property of the commit rather than of behaviour. **S16 flags a rendered-output change with no task owning its visual verification.** **S17 flags a test-like acceptance criterion with no named test.** **S18 flags a prompt section that reads an input (a field, a list, a placeholder) its reader is never given.** A task can name the test cases that prove it in a `tests:` list.
- **`executing-dag-plans`** — read a DAG plan, topo-sort, dispatch ready tasks in parallel. Per-task review (two-stage spec→quality, or a merged single-pass review for small/mechanical tasks). Auto-retry-once on `BLOCKED`, one step up: the next model tier, or higher effort for a task already on `opus`. Advances as subagents finish, without waiting for "continue". Before the first dispatch, and on every resume, `plan-state preflight` checks the unfinished tasks' text for path defects (a file the text edits but `files:` omits, a missing file no task creates, a stale line citation); an error halts the run. A task's named tests are checked by `verify-tests` before review: each case must fail on the code as it was when the task started and pass on its last commit, built in throwaway worktrees; a failed check is a fix round. A task whose review still returns ISSUES after 3 fix rounds is marked `failed`. Halt-downstream on failure; let parallel branches finish.
- **`updating-dag-plans`** — mutate `pending`/`ready` tasks mid-flight. `running`/`done`/`failed`/`skipped` are immutable history.
- **Checkpoint waves (opt-in)** — one plan and one gate 2, shipped as 2 to 4 merge requests cut while the plan runs. Tasks carry `wave:`; a `checkpoint: true` task ends each wave but the last, and a `final_gate: true` task ends the last. `plan-state waves` writes the barrier edges, rule 18 checks them, and `wave-cut` checks that the wave touched only its declared files, then makes the cut and the wave branch. The plugin hands over at the cut: merge requests are the host repo's business. A plan without wave fields behaves exactly as before. See `plan-format.md` §Checkpoint waves and `docs/examples/two-wave-plan.md`.
- **`auditing-artifacts`** — audit a spec (gate 1) or a plan (gate 2) by fanning out independent single-concern **lenses in parallel**, then reconciling them into one severity-classified verdict. See below.

## Parallel lens auditing

```
brainstorm → spec → [gate 1: audit-spec] → writing-dag-plans → [gate 2: audit-plan] → executing-dag-plans
```

A broad "audit this spec" prompt draws **one** sample of which concern the auditor looks hardest at — so a later round finds real material because it is a *new draw*, not a deeper look. Worse, each serial round reads the artifact **as fixed by the previous round**, so the fresh-context independence that makes auditing work decays with every round. Parallel lenses convert that luck into coverage while keeping independence maximal.

- **Spec lenses (6):** `absence` · `ambiguity` · `grounding` · `charter` · `coherence` · `design`
- **Plan lenses (8):** `coverage` · `dag-integrity` · `grounding` · `charter` · `context-sufficiency` · `verifiability` · `coherence` · `ambiguity`

Before dispatch, a path pre-pass (`resolve-declared-paths`) resolves every path the artifact declares once and hands the resulting tables to every lens verbatim, replacing N private resolutions with one shared one; if it cannot run, every lens is told explicitly rather than left to assume.

Three rules do most of the work:

1. **Severity is gated on a named failure.** DRY/SRP/SoC observations are `DEFERRED` unless the lens can name the concrete failure — a compile error, a boot-time DI failure, an enforced CI check, or two copies that *will* silently drift because no shared import path exists. An unbounded criterion with gating power is what produces endless revision cycles.
2. **Claims are grounded in code.** `file:line` for positive claims; **two independent search strategies** for negative ones; docs and `CLAUDE.md` are never evidence about code. A lens's "no finding" is itself a claim, held to the same bar.
3. **The reconciler resolves interacting findings jointly.** Fixing findings one at a time is how a fix for A becomes finding B next round. Contradictory lens verdicts are surfaced explicitly and adjudicated on **evidence completeness, not lens count** — one lens that traced the whole mechanism beats five that traced one end. Severity may be downgraded but never silently deleted; every downgrade is logged.

Gate 2 may not reopen gate 1: the spec is frozen once planning starts. Re-audits are **diff-scoped** — the changed sections plus their dependents, never a whole-document re-read, which is what reopens settled ground.

Per-repo knowledge lives in an optional `.claude/audit-charter.md` (enforcement map, recurring bug classes, named per-layer reference implementations, frozen decisions). Without it the lenses read the repo's own `CLAUDE.md`, convention, and boundary docs and say so.

## Multi-plan superspecs (fan-out)

When a spec fans out into ~3+ interlocking pieces with separate review/lifecycles (e.g. a shared library + its first consumer, or a core engine + N adapters), `writing-dag-plans` authors a thin **superspec-charter** first — the connective tissue no single plan owns: the cross-plan contract surface (shared types/schemas), shared invariants every child must uphold, and the build-order gate between children. You then run the skill once per child plan. Children run in parallel where the contracts allow: a child starts when the contracts it consumes have merged. Single-deliverable specs skip the charter (one spec → one plan). You don't invoke this separately: run `/parallel-dag-execution:plan` as usual and the skill's fan-out checkpoint decides whether to charter first.

That is a *delivery* charter, written over one approved spec. A *design* charter is written earlier, when a brainstorm finds several projects before any spec exists: `/parallel-dag-execution:charter` writes one, and each child then gets its own spec and gates. Both kinds use one template (`charter_kind: delivery | design`). Its Children table holds `plan`, `owner`, `depends on` (a child or a single contract, for a partial dependency) and `ships alone`, but no status: status comes from the child plans. Each contract names the one child that owns it. Child plans point back with `parent:` and `child:`. `plan-state charter <file>` checks that every dependency names a child or a contract, that every contract has one owner, and that the children have no cycle.

The field names are this plugin's: `charter_kind`, `children`, and `parent` / `child` on plans. A repo whose status board uses other names maps them there.

## Slash commands

- `/parallel-dag-execution:charter [brainstorm]` — write a design superspec charter when a brainstorm finds several projects
- `/parallel-dag-execution:audit-spec <spec>` — gate 1: audit a spec before planning
- `/parallel-dag-execution:plan <spec>` — author a DAG plan
- `/parallel-dag-execution:audit-plan <plan>` — gate 2: audit a plan before execution
- `/parallel-dag-execution:execute <plan>` — run it
- `/parallel-dag-execution:update <plan>` — change it mid-flight

Both audit commands accept `--full` to force a whole-artifact re-audit instead of a diff-scoped one.

## Subagents bundled

- `dag-implementer` — TDD-disciplined task implementer.
- `dag-spec-reviewer` — spec compliance checker (catches over-build and under-build).
- `dag-quality-reviewer` — code quality reviewer.
- `dag-merged-reviewer` — combined spec + quality review in one pass for small/mechanical tasks (opt-in via `review_mode: merged`).
- `dag-auditor` — one lens of a parallel pre-execution audit. Dispatched N times concurrently with a different lens each time; the lens arrives in the prompt, so adding a lens is a catalog row, not a new agent.
- `dag-audit-reconciler` — merges the lens reports into one verdict. Distinct from `dag-spec-reviewer`: the auditors read the **document before any task runs**; the reviewers read **committed code** during execution.

Each agent pins its model and effort in its frontmatter: Sonnet at `medium` for the implementer and reviewers, Opus at `high` for the auditor and reconciler. The plan's tier hints override the model per dispatch.

### Which model runs the controller

The session you run `/parallel-dag-execution:execute` in is the controller. It does bookkeeping and dispatch; the subagents do the work. Opus 5.5 is the recommended controller. Fable 5.2 also works, but it costs twice as much per token and delegates readily. At high effort it tends to start its own subagents to review work that this plugin's review chain already reviews.

## Install

Once the repo is on GitHub:

```
/plugin marketplace add BrettNye/parallel-dag-execution
/plugin install parallel-dag-execution@parallel-dag-execution
```

## Local development

Clone and load directly without going through a marketplace:

```
claude --plugin-dir /path/to/parallel-dag-execution
```

Hot-reload after edits with `/reload-plugins`.

**If you installed from a directory marketplace, `/reload-plugins` will not pick up
your edits.** It re-reads a version-pinned copy under
`~/.claude/plugins/cache/<marketplace>/<plugin>/<version>/`, so a `plugin.json` version
bump needs a *new* cache directory and reloading cannot create one. Refresh the
marketplace's view of the directory first, then reinstall:

```
/plugin marketplace update <marketplace-name>
/plugin install <plugin>@<marketplace-name>
```

Skipping the `update` step is silent — the reload reports success and keeps serving the
old copy.

## Testing

`tests/fixtures/` holds fixtures for both halves of the plugin: plan-validation
fixtures under `contracts/`, `review-mode/`, and `tiers/`, and audit fixtures under
`audit/`.

Audit fixtures are prompt-level, not unit tests — a lens is a model dispatch, so there
is no assertion harness. Each is scored by dispatching the named lens at it and
checking the report against the header's declared severity and substrings. Start at
[`tests/fixtures/audit/README.md`](tests/fixtures/audit/README.md), which documents the
`should-flag` / `should-defer` / `should-pass` buckets, why the middle one exists, and
which lenses have no fixture yet. `dag-audit-reconciler` has a separate harness with
its grading keys held outside the tree it reads.

The helper scripts have real test suites. Run each with bash:

```sh
bash tests/plan-state/plan-state.test.sh                    # plan validation, ready set, status changes, rendering
bash tests/plan-state/waves.test.sh                         # checkpoint waves: rule 18, waves, waveinfo, cut
bash tests/plan-state/unchanged.test.sh                     # plans without waves match 0.7.0's output byte for byte
bash tests/wave-cut/wave-cut.test.sh && bash tests/wave-cut/dry-run.test.sh  # clean-cut check, the cut, resume
bash tests/resolve-declared-paths/resolve-declared-paths.test.sh
bash tests/audit-stats/audit-stats.test.sh                  # per-lens counts over reconciler reports
bash tests/commit-safe/concurrent-commit.test.sh && bash tests/commit-safe/stale-lock.test.sh
```

`skills/writing-dag-plans/plan-state` does the plan bookkeeping that has one right
answer: structural validation, the ready set, status changes with the failure
cascade, the pre-dispatch path check (`preflight`), the review-round count (`round`),
the checkpoint-wave barrier edges (`waves`), the mermaid block and the ASCII tree. The skills call it instead of doing
that work in the model.

## Composition with superpowers

This plugin assumes you've already invoked `superpowers:brainstorming` to produce the spec. Subagent definitions auto-load `superpowers:test-driven-development`, `superpowers:verification-before-completion`, and `superpowers:requesting-code-review` via the `skills:` frontmatter field — no copy-paste of TDD discipline into prompts.

## Visualization

Every plan write or update produces:

1. A **mermaid block embedded at the top of the plan file**, regenerated from scratch each time. Status-driven node coloring (`pending`/`ready`/`running`/`done`/`failed`/`skipped`).
2. An **inline ASCII tree printed to the terminal** for at-a-glance verification.

The plan file is one source of truth — visualization, task definitions, and live execution state all live in it.

## License

MIT — see [LICENSE](./LICENSE).
