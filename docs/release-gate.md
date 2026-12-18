# Gate a CLI release in GitHub Actions

Use the gate when build scripts, operators, or scheduled jobs rely on your CLI
arguments. Put representative downstream commands in a case suite checked in at
the release tag. For example, a deployment CLI can check that an old dry run
still parses, a reused short flag still updates the same field, and an implicit
rollback still uses one step.

## Add a capture entry point

Add a MoonBit main package such as `cmd/argv-capture`. It takes the case suite
file path as its only argument, reads it with `cases_from_json`, and passes the
real parser to `capture`, `capture_stable`, or a parser adapter. Print exactly
one `Snapshot::to_json()` document to stdout. Keep diagnostics on stderr and
return a nonzero status if capture fails. An optional workflow profile can pass
one additional argument before the case suite path.

The capture package and case suite must be present when you create the baseline
release tag. Keep the case suite and its repository-relative path at that tag.
Both captures receive a copy of those same UTF-8 case data. Choose case values
and parser inputs safe to expose in workflow artifacts. Keep parser-dependent
environment inputs controlled in the capture package, and do not dispatch real
command handlers.

## Use the workflow as a pull request check

Create `.github/workflows/cli-compatibility.yml` in the CLI repository.
Replace both instances of `GATE_COMMIT_SHA` with the same vetted full commit
from argv-drift. Change the tag, paths, and identifiers to match your project.
Use 1 to 256 printable ASCII characters without spaces for each of `tool`
and `collector`.

```yaml
name: Check CLI compatibility

on: pull_request

permissions:
  contents: read

jobs:
  argv-drift:
    uses: cosettese/argv-drift/.github/workflows/cli-release-gate.yml@GATE_COMMIT_SHA
    with:
      gate-revision: GATE_COMMIT_SHA
      baseline-ref: refs/tags/v1.4.0
      candidate-revision: ${{ github.event.pull_request.head.sha }}
      suite-path: test/contracts/cli-cases.json
      capture-package: cmd/argv-capture
      tool: acme/deploy-cli
      collector: deploy-cli/parser-observer-v1
```

GitHub runs the gate in three Ubuntu jobs. The first checks out the release
and captures its parser using the release's case suite. The second checks
out the exact PR commit and retrieves the original suite. The third runs
the pinned argv-drift code and reads captured artifacts without building the
candidate. Use a distinct `artifact-prefix` for each call if a workflow
compares multiple releases.

The review job publishes a Markdown summary and a review artifact containing
`review.md` and `report.json`. The report includes the resolved revisions and
any findings. A regression fails the job after the report is written. Invalid
evidence produces a diagnostic JSON instead of a compatibility decision.
Open the workflow run associated with the PR check to see the summary.
If a full report exceeds GitHub's job summary limit, the summary points to
the artifact with both complete reports.

The gate requires GitHub-hosted Ubuntu runners and executes capture packages
on MoonBit's Wasm target. Native-only parsers and external capture commands
are outside this workflow's current contract. Call it from `pull_request`
with read-only permissions and no inherited secrets. Repository maintainers
choose the release ref, tool and collector identifiers. These metadata checks
catch mixed-up artifacts and case suites. A PR can change its own capture code,
so audit capture changes when reviewing the PR.

## Reproduce the gate locally

From an argv-drift Git clone with full history, run:

```sh
moon run --deny-warn scripts/verify-release-gate.mbtx
```

The verifier creates a release tag inside a temporary clone, captures baseline
behavior from the tagged revision and runs the candidate collector from a
different commit. It checks four findings across three database migration
calls, rejects a wrong collector identifier and a wrong checkout, then repeats
the review with the corrected profile. It verifies the exit codes, provenance,
JSON report and step summary. No database or GitHub credentials are needed.

On GitHub, **Demo CLI release gate** accepts a `regressed` profile to demonstrate
the failed job and a `compatible` profile to demonstrate a passing review. The
demo uses a fixed historical commit for the baseline. Consumer workflows can
use a release tag like in the example above.

## Verify existing captures

If you already have two plain snapshots and know where they were produced,
attach the workflow's trusted identity to each one before running the review.

```sh
moon run --target wasm cmd/argv-drift -- attach-identity old.json "$TOOL" "$OLD_SHA" "$COLLECTOR" > old-evidence.json
moon run --target wasm cmd/argv-drift -- attach-identity new.json "$TOOL" "$NEW_SHA" "$COLLECTOR" > new-evidence.json
moon run --target wasm cmd/argv-drift -- check-evidence old-evidence.json new-evidence.json "$TOOL" "$OLD_SHA" "$NEW_SHA" "$COLLECTOR" cases.json
```

Add `--markdown` before `check-evidence` for Markdown output. Exit statuses
`0`, `1`, and `2` mean compatible, regression, and invalid evidence,
respectively. Plain snapshots remain supported by the existing `check` command.

The `argv-drift/evidence-v1` envelope wraps one existing snapshot, the tool,
full lowercase Git hash, collector identifier, and suite digest. The digest
covers the UTF-8 JSON with the `argv-drift/case-suite-v1` format marker, cases
ordered by ID, and fields sorted within each case. Argument order and literal
values remain significant. The review recalculates the digest from each
snapshot and from the independently provided case suite. Unknown or duplicate
JSON keys and malformed inputs are rejected.

## Approve a change in context

Use the evidence files and identifiers from the previous example.

```sh
moon run --target wasm cmd/argv-drift -- check-evidence old-evidence.json new-evidence.json "$TOOL" "$OLD_SHA" "$NEW_SHA" "$COLLECTOR" cases.json --approval-draft > review.json
```

Keep only the entries you reviewed, supply a nonblank `reason` on each,
and optionally add `expires_on` in YYYY-MM-DD form. Leave the baseline,
digest, finding and context intact. The draft itself exits 0 when written.
Run the gate with the reviewed file and an explicit policy day.

```sh
moon run --target wasm cmd/argv-drift -- check-evidence old-evidence.json new-evidence.json "$TOOL" "$OLD_SHA" "$NEW_SHA" "$COLLECTOR" cases.json --approvals review.json --as-of 2027-01-30
```

A verified candidate rebuild can reuse a decision when its case is identical.
A different baseline identity, changed suite or any change to that case's
observations invalidates the decision, even if the approved field is unchanged.
Unapproved changes in other cases still block with status 1. Stale contexts,
expired decisions and legacy documents exit 2. Use `EvidenceReview::approval_draft`
and `EvidenceReview::check_approvals` in a library. The reusable workflow
uses strict comparison by default.
