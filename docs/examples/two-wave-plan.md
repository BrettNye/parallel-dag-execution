---
title: csv-export
created: 2026-12-17
target_branch: main
wave_branch: feat/csv-export-wave-{n}
---

```mermaid
flowchart TD
    escape["escape: csv field escaping<br/>files: src/csv/escape.sh, tests/csv/escape.test.sh"]
    row["row: csv row formatter<br/>files: src/csv/row.sh, tests/csv/row.test.sh"]
    gate-1["gate-1: wave 1 gate<br/>files: docs/gates/csv-export-wave-1.md"]
    export-cmd["export-cmd: export command<br/>files: src/commands/export.sh, tests/commands/export.test.sh"]
    export-docs["export-docs: export docs<br/>files: docs/commands/export.md"]
    gate-final["gate-final: final gate<br/>files: docs/gates/csv-export-final.md"]
    escape --> row
    row --> gate-1
    row --> export-cmd
    gate-1 --> export-cmd
    export-cmd --> export-docs
    export-docs --> gate-final

    classDef done fill:#90ee90,stroke:#333
    classDef running fill:#87ceeb,stroke:#333
    classDef ready fill:#fffacd,stroke:#333
    classDef failed fill:#ffb6c1,stroke:#333
    classDef skipped fill:#d3d3d3,stroke:#333,stroke-dasharray: 5 5
```

## Context

An example of a plan with checkpoint waves (see `skills/writing-dag-plans/plan-format.md`
§Checkpoint waves). It adds CSV export to a small reporting tool, in two merge requests:

- **Wave 1** adds the row formatter and its escaping. It changes no command, so it can be
  reviewed and merged on its own while wave 2 runs.
- **Wave 2** adds the `export` command and its docs, which use the formatter.

The paths are illustrative; this plan is not meant to be executed in this repository.
`tests/wave-cut/dry-run.test.sh` runs it in a scratch repository to show the cut and a resume.

## Tasks

## Task: csv field escaping

```yaml
id: escape
wave: 1
depends_on: []
files: [src/csv/escape.sh, tests/csv/escape.test.sh]
status: pending
```

Quote a field when it holds a comma, a quote or a newline, and double any quote inside it.

## Acceptance criteria

- `escape 'a,b'` prints `"a,b"`; `escape 'say "hi"'` prints `"say ""hi"""`; `escape plain` prints `plain`.

Test file: `tests/csv/escape.test.sh`.

## Task: csv row formatter

```yaml
id: row
wave: 1
depends_on: [escape]
files: [src/csv/row.sh, tests/csv/row.test.sh]
status: pending
```

Join escaped fields with commas into one row.

## Acceptance criteria

- `row a 'b,c'` prints `a,"b,c"`.

Test file: `tests/csv/row.test.sh`.

## Task: wave 1 gate

```yaml
id: gate-1
wave: 1
checkpoint: true
depends_on: [row]
files: [docs/gates/csv-export-wave-1.md]
status: pending
```

Run the wave 1 gate and write its record to `docs/gates/csv-export-wave-1.md`. Change nothing else.

## Acceptance criteria

- The record lists every test suite that builds against or calls `src/csv/`, not only the two this wave edited, with each suite's named failures at the wave's tip and at the base.
- The base is `wave_base`, or, once the target branch has been merged into the plan branch, the newest target-branch commit on it, with its results rebuilt there.
- No name fails at the tip that passed at the base. A name that failed at both is listed, not counted.
- The gate runs in the background and writes its progress to the record, so a restarted task resumes from the record.

Test file: `docs/gates/csv-export-wave-1.md` (the record is the evidence).

## Task: export command

```yaml
id: export-cmd
wave: 2
wave_reason: it is the first caller of the formatter; reviewers want the formatter merged on its own first
depends_on: [row, gate-1]
files: [src/commands/export.sh, tests/commands/export.test.sh]
status: pending
```

Add `report export --csv <file>`, writing one row per record through `src/csv/row.sh`.

## Acceptance criteria

- `report export --csv out.csv` on the two-record fixture writes a header and two rows.

Test file: `tests/commands/export.test.sh`.

## Task: export docs

```yaml
id: export-docs
wave: 2
depends_on: [export-cmd]
files: [docs/commands/export.md]
status: pending
```

Document `report export --csv`, with the escaping rules.

## Acceptance criteria

- The page shows one example of a field that needs quoting and its output.

Test file: none (docs only).

## Task: final gate

```yaml
id: gate-final
wave: 2
final_gate: true
depends_on: [export-docs]
files: [docs/gates/csv-export-final.md]
status: pending
```

Run the plan's final gate over everything the plan affects and write its record to
`docs/gates/csv-export-final.md`, under the same rules as the wave 1 gate.

## Acceptance criteria

- The record lists every affected suite's named failures at the tip and at the base, and no new name fails.

Test file: `docs/gates/csv-export-final.md` (the record is the evidence).
