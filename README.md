# argv-drift

[![Verify](https://github.com/cosettese/argv-drift/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/cosettese/argv-drift/actions/workflows/ci.yml)
[![Mooncakes 0.1.4](https://img.shields.io/badge/Mooncakes-0.1.4-166534)](https://mooncakes.io/docs/cosettese/argv-drift@0.1.4)
[中文快速上手](#中文快速上手)


argv-drift checks whether the same downstream command still means the same
thing after a CLI upgrade. It records the selected command, the values and
sources of observed parameters, and the parser's disposition. A release gate
compares those records and identifies the exact scripted call that changed.

Use it for command-line tools called by build pipelines, runbooks, and scheduled
jobs. A renamed flag can reject an old call. A reused short option can be more
subtle because the old call still parses while writing to a different parameter.

## Install from Mooncakes

Use MoonBit with `moonc >= 1.0.0-rc3`. Check with `moon version --all`.
In an existing MoonBit module, install the library and import it in the
package that performs the comparison.

```sh
moon add cosettese/argv-drift@0.1.4
```

```moonbit
import {
  "cosettese/argv-drift" @drift,
}
```

Use the source checkout below for the CLI and the runnable examples.
The [registry test](scripts/verify-registry.mbtx) shows a complete library call.

## Quick demo

From the repository root, see how the same arguments resolve before and
after an upgrade. This command runs both parsers without calling a database.

```sh
moon run --target wasm examples/migrations -- overview regressed examples/migrations/cases.json
```

The expected summary is `Checked 4 calls, 3 changed, 4 findings.`
The `-s` call loses one binding and gains another. Replace `regressed` with
`compatible` to see zero changes. The overview shows the highest risk per
call and exits 0 on successful rendering. Use `check` or `check-risk` to
block a release. Invalid or incomparable inputs exit 2.

## 中文快速上手

argv-drift 帮助 CLI 维护者在发布前检查脚本是否还能按原意运行。比如
`-s 5` 在升级前指定迁移步数，升级后可能被当作最大尝试次数。两次解析都成功，
脚本的行为却已改变。

使用 `moon version --all` 确认编译器至少为 `1.0.0-rc3`。在现有 MoonBit
模块中执行 `moon add cosettese/argv-drift@0.1.4` 可安装库。要运行仓库演示，
可在空目录执行以下命令。

```sh
git clone https://github.com/cosettese/argv-drift.git
cd argv-drift
moon update
moon run --target wasm examples/migrations -- overview regressed examples/migrations/cases.json
```

| 调用 | 升级前 | 升级后 | 最高风险 |
| --- | --- | --- | --- |
| `db migrate up -s 5` | 迁移 5 步 | 最大尝试次数为 5 | CRITICAL |
| `db migrate down` | 默认回滚 1 步 | 默认回滚 2 步 | HIGH |
| `db migrate up --dry-run` | 接受预览参数 | 拒绝解析 | HIGH |
| `db migrate down --steps 1` | 显式回滚 1 步 | 显式回滚 1 步 | OK |

示例只调用解析器，不执行迁移。第一条调用同时失去和获得一个参数绑定，
因此共 3 条调用发生变化、产生 4 条差异。将 `regressed` 改为 `compatible`
可复验兼容版本。也可以复制用例文件，修改 `argv` 和 `fields` 后传入新路径。
`overview` 正常展示后返回 0。需要拦截发布时使用下方的 `check` 或 `check-risk`，
退出码 1 表示触发门禁，2 表示输入无效或无法比较。快照会保留参数原文，请使用脱敏数据。

## Install from source

```sh
git clone https://github.com/cosettese/argv-drift.git
cd argv-drift
moon update
moon check --target all --deny-warn
moon run --target wasm cmd/argv-drift -- --help
```

To use the library in a second module, place the two checkouts side by side
and create a parent `moon.work` containing
`members = ["argv-drift", "my-cli"]`. Add `"cosettese/argv-drift@0.1.4"`
to the consumer's `moon.mod` imports. The workspace supplies that version
from source. See [the consumer module](integration/consumer/moon.mod)
and [package imports](integration/consumer/moon.pkg) for a test-only setup.
For application code put the package imports in the normal import block.
This procedure does not require a Mooncakes release of argv-drift.

## Run the database migration example

Use a stable channel toolchain with `moonc >= 1.0.0-rc3`.
Run from the repository root:

```sh
moon run --deny-warn scripts/verify-demo.mbtx wasm
```

The script invokes the real cmder parser for four published-example-derived
commands. It captures an old release, a documentation-only change, and a release
with three independent regressions. The latter drops `--dry-run`, reuses `-s`
for `max-attempts`, and increases the implicit rollback count from one to two.
An explicit one-step rollback still passes. The example requires no database
and does not dispatch command handlers.

To see the candidate report directly, in a POSIX shell or PowerShell 7.4+:

```sh
moon run --target wasm examples/migrations -- baseline examples/migrations/cases.json > baseline.json
moon run --target wasm examples/migrations -- regressed examples/migrations/cases.json > candidate.json
moon run --target wasm cmd/argv-drift -- check baseline.json candidate.json
```

There are four findings across three cases. A reused short option changes two
bindings. The check prints a JSON report to stdout and exits `0` for matching
evidence, `1` for a difference, or `2` for invalid or incomparable evidence.
Errors are written to stderr.

## Block changes by risk

```sh
moon run --target wasm cmd/argv-drift -- check-risk baseline.json candidate.json high
```

Use `assess_risk(report, threshold=High)` in a library. The default `review`
blocks every finding, including source-only and rejection-code changes.
`high` blocks changes of outcome, type, default or value, plus critical
changes. `critical` blocks route redirects and possible rebindings. A lost
and a gained argv binding in one invocation suggest a reassignment, as does
an argv value that moves to another field, such as swapped operands. The
snapshots cannot prove which token supplied each binding. All findings stay
in the JSON with their reasons and blocking decisions. The example returns
1 with two critical bindings and two high-risk changes. Invalid input exits 2.

## Run a release gate in GitHub Actions

Run the same capture package at a trusted release tag and at the candidate
commit. The reusable workflow records the exact revisions, checks both captures
against the release's case suite, and publishes a Markdown job summary plus a
JSON artifact. See the [release gate setup and local walkthrough](docs/release-gate.md).

## Replay two real BatchContour builds

```sh
moon run --deny-warn scripts/verify-batchcontour.mbtx
```

The verifier clones [BatchContour](https://github.com/cosettese/batchcontour)
into a temporary directory. Pass a local checkout with both revisions as
the last argument to avoid the clone from GitHub. Git, MoonBit and access
to uncached dependencies are required. Only run this with trusted sources.

The script builds Wasm at `37f65c1` and `8633ebe` and runs identical argv
against both. It independently checks that `assemble` returns the same JSON
and that `import-actions` goes from a usage rejection to a successful import.
The gate must identify exactly that transition, then pass a self-comparison.
This external process check observes command acceptance only. It cannot
inspect internal option bindings or establish third-party adoption.

## Measure release workloads

Run `moon bench --release --target wasm --deny-warn` for snapshot comparison,
coverage planning and release history at 100, 1,000 and 10,000 cases.
See the [workload definitions and measured baseline](docs/benchmarks.md).

## Package and downstream verification

To test the published version from a fresh module, run from the repository root:

```sh
moon run --deny-warn scripts/verify-registry.mbtx
```

This requires registry access and Node.js. The script installs
`cosettese/argv-drift@0.1.4`, checks its version and registry origin with
`moon tree --json`, then tests snapshot round trips, route changes,
approval isolation and independent draft entries on Wasm, Wasm-GC and
JavaScript. Push and pull request builds use `--latest` to test the current
public release while the candidate is still unpublished. After publishing,
run the Verify workflow manually to test the exact version above.

Build the source archive with `moon package`. To check the archive before
distribution, run:

```sh
moon run --deny-warn scripts/verify-archive.mbtx portable
```

The verifier unpacks the archive and checks that the module version, README
installation commands, badge and registry probe agree. It runs the migration example, then
runs four independent consumer tests per selected target. These exercise
both parser adapters, coverage planning, policy decisions, release history,
short-option checks and verification of an incomplete migration.
The demo also replays the expanded five-case suite and checks that a
malformed policy produces no report before testing recovery.
It uses the system `tar` on Windows and `unzip` on Linux and macOS.
Use `all` to include native tests, or `native` to check only the native
consumer on a machine with a supported C toolchain.
The [changelog](CHANGELOG.md) records the initial version's scope.

## Add a release check to your CLI

1. Create a case suite from commands your consumers already run. Use the same
   suite for both releases. An `argv` array excludes the executable name and
   retains each argument as one string. `fields` contains the parser's canonical
   parameter names. List both fields if a spelling might be reassigned.
2. In a small capture entry point in your own module, pass the actual
   `@cmder.CliApp` and the case suite to the adapter. Run that entry point on
   each release and save the two snapshots.
3. Run `argv-drift check baseline.json candidate.json` as a required CI step.
   Treat stdout as an artifact and use the process status as the gate decision.

```json
{
  "cases": [
    {
      "id": "release/rollback-one-migration",
      "argv": ["db", "migrate", "down"],
      "fields": ["steps"]
    }
  ]
}
```

In the capture package, import `cosettese/argv-drift` as `@drift` and
`cosettese/argv-drift/cmder` as `@capture`.

```moonbit
let cases = @drift.cases_from_json(case_file_contents)
let snapshot = @capture.capture(app, cases)
println(snapshot.to_json().stringify(indent=2))
```

For another parser, `@drift.capture(cases, evaluate)` accepts an adapter that
returns a structured `Observation`. `Snapshot::from_json` validates previously
captured evidence. `compare` returns a structured `Report` for embedding and
`Report::to_json` provides the CI representation.

## Find holes in a capture suite

```sh
moon run --target wasm cmd/argv-drift -- check-coverage baseline.json examples/migrations/coverage.json
```

The example covers 6 of 8 goals. It never supplies `max-attempts` explicitly
or combines `steps` with `dry-run` in the same invocation. An empty witness
list identifies each gap. The command exits 1 for missing goals, 0 for full
coverage and 2 for invalid inputs. Only successful parses count. A field
must have source `argv` for an explicit or combination goal. Default goals
require source `default`. Help, rejections and out-of-scope routes are listed
separately. Declare all four keys on each route, including empty arrays.

Use `analyze_coverage(snapshot, targets)` with explicit route goals or
`@capture.coverage_targets(app, pairwise=true)` for a cmder application.
Pairwise checks are optional because some flags may be mutually exclusive.

### Generate boundary cases from cmder

Freeze the baseline declarations once and replay exactly the same file:

```sh
moon run --target wasm examples/migrations -- boundaries > generated.json
moon run --target wasm examples/migrations -- baseline generated.json > old.json
moon run --target wasm examples/migrations -- regressed generated.json > new.json
moon run --target wasm cmd/argv-drift -- check-coverage old.json examples/migrations/coverage.json
moon run --target wasm cmd/argv-drift -- check old.json new.json
```

The 62 probes cover all eight example goals. The last command intentionally
exits 1 with 29 findings. Use `@capture.boundary_cases(app, limit=1000)`
and `@drift.cases_to_json(cases)` in your own project. The limit counts unique
argv arrays and exceeding it fails the whole operation. Probes include short
options, repeated flags, missing and empty values, Int32 edges, positionals
and the end-of-options marker. Some deliberately fail parsing. Keep real
workflows alongside these probes because generated values cannot infer
domain constraints or exhaust every combination.

### Fill coverage gaps without replacing production cases

After generating `old.json` above, use the same baseline parser to capture
the existing suite and the probe pool. Run the selected suite again to
confirm the projection.

```sh
moon run --target wasm examples/migrations -- baseline examples/migrations/cases.json > base.json
moon run --target wasm cmd/argv-drift -- plan-coverage base.json old.json examples/migrations/coverage.json --suite > expanded.json
moon run --target wasm examples/migrations -- baseline expanded.json > replay.json
moon run --target wasm cmd/argv-drift -- check-coverage replay.json examples/migrations/coverage.json
```

One of 62 probes fills both gaps. All four existing cases stay in the suite,
giving five calls and eight covered goals. Omit `--suite` to inspect the
added and skipped IDs, original coverage, projected coverage and replay suite.
The exit code is 0 for full projected coverage, 1 for remaining gaps (the
partial plan is still emitted), or 2 for invalid input.

`plan_coverage(base, probes, targets)` chooses the largest remaining gain,
then fewer tokens, then lexical ID. A reverse pass removes redundant
additions. This does not guarantee the smallest possible set. Only the
declared goals drive selection. Keep negative tests in the baseline.
Shared IDs must have identical inputs and observations. Plain snapshots
cannot establish that separate captures used the same build or environment.

### Check short-option equivalence with generated values

```sh
moon run --target wasm examples/migrations -- spellings compatible
moon run --target wasm examples/migrations -- spellings regressed
```

`@capture.audit_spellings(baseline, candidate, limit=1000)` pairs each
declared short option with its long form. It supplies required arguments
and probes flags, Int32 extremes, empty values, spaces, Unicode and equals
signs. Both baseline spellings must parse identically. The candidate short
form must reproduce the original route, values and sources. No handlers run.

The compatible example passes ten pairs. The regressed one exits 1 with
five failures because the up command reassigns `-s`. A missing short option
set, invalid reference pair or exceeded limit produces an error (exit 2).
Samples cannot infer custom validation constraints. Inspect the reported
input and keep domain-specific cases for those commands.

The test suite also enumerates all 32 binary histories of five releases
and 100 ordered token pairs for snapshot round trips and migration collisions.
Run `moon test --target wasm --deny-warn` to reproduce these checks.

### Reduce a failing command

```sh
moon run --target wasm examples/migrations -- minimize examples/migrations/reduce.json preview
```

This example selects an outcome change and reduces eight tokens to
`db migrate up --dry-run`. The returned `suite` can be replayed as a cases
file. Retain the original for release checks. `kept_indices` maps tokens
back to zero-based positions, even when values repeat.

Use `@capture.minimize_regression(old, new, input, finding)` for cmder or
`@drift.minimize_regression(input, finding, old_observer, new_observer)`
for deterministic, side-effect-free callbacks. Each attempt runs both
parsers. Initial evidence must match exactly. Deletions preserve parsed
routes, rejection codes and messages, and both values of a targeted binding.
For an outcome change, other bindings can change, including which remaining
value a flag consumes. Inspect the returned report before adopting a case.

A complete result admits no further single-token deletion under these
checks. Global shortest length is not guaranteed. The default budget of 256
pairs includes the initial replay. Exhaustion returns the last verified case
with `complete: false`. Observer errors abort the search.

## Trace a case across releases

Pass labels and captures oldest first, using the same suite for every release.
For example, replay a rollback with the migration snapshots:

```sh
moon run --target wasm cmd/argv-drift -- trace-releases v1 baseline.json v2 candidate.json rollback baseline.json
```

`trace_releases` compares neighbors for diagnostics and uses the first release
as the reference for active cases. A case is restored when all its findings
clear. A later difference on that case counts as recurring, even if another
field changed. This inspection returns 0 on valid input and 2 for invalid
or incomparable histories. Use `check` for a blocking verdict.

## Preflight a migration

Run `moon run --target wasm cmd/argv-drift -- lint-migrations baseline.json examples/migrations/rules.json`
before editing downstream commands. `MigrationPlan::warnings()` flags empty argv,
changes to the first `--` delimiter or its literal tail, different inputs
merging into one destination (including unchanged cases), and destinations
matching another rule's source. Every link in a cycle is reported.
These are structural review signals. Rules remain case-specific and never
chain automatically. Exit 1 requests review, 2 indicates invalid input.
Even when the command returns 0, verify the candidate parser separately.

## Apply per-case release gates

Run `moon run --target wasm cmd/argv-drift -- check-policy baseline.json candidate.json examples/migrations/policy.json`.
The example blocks critical changes globally, high or worse for implicit
rollback, and every change for previews. Use `RiskPolicy::from_json` and
`policy.evaluate(baseline, candidate)` to apply this in a library.
The required `cases` object maps exact IDs to thresholds. Use an empty
object for a uniform gate. Unknown IDs, duplicates and weaker thresholds
fail with exit 2. The report retains nonblocking findings and shows the
effective threshold per finding. Exit 1 means at least one decision blocked.

## Check every supported release

When users upgrade from multiple versions, keep a snapshot for each supported
release and run one gate. The snapshots must share the candidate's case suite.

```sh
moon run --target wasm cmd/argv-drift -- check-releases candidate.json v1.4 release-1.4.json v1.5 release-1.5.json
```

The report names each release and retains every compatibility finding. Exit
`1` means that at least one comparison found a regression. Exit `2` means
that the release list or evidence is invalid. Use
`compare_releases(baselines, candidate)` to embed this check.

When retained releases use different suites, generate a candidate suite
covering all their cases and observed fields. Capture it once with the
candidate, then verify exactly that coverage:

```sh
moon run --target wasm cmd/argv-drift -- plan-releases v1.4 release-1.4.json v1.5 release-1.5.json > combined.json
# Capture combined.json with the candidate's parser to produce candidate.json.
moon run --target wasm cmd/argv-drift -- verify-release-plan candidate.json v1.4 release-1.4.json v1.5 release-1.5.json
```

Each baseline is checked against its own portion of the candidate. Reusing a
case ID requires identical literal argv even when the observed fields differ.
Use `plan_releases`, `ReleasePlan::cases_json`, and `ReleasePlan::verify` to
embed this workflow.

## Review an intentional change

For identified releases use [contextual approvals](docs/release-gate.md#approve-a-change-in-context).
They check the baseline revision, suite, route and complete observations
alongside each accepted change. The plain snapshot workflow below checks
individual findings only.

Run `check` and review its findings. Copy a change the team has explicitly
accepted into an `approvals.json` entry with a nonblank `reason` and the
complete `finding` object. Keep that file in review alongside the change.

```sh
moon run --target wasm cmd/argv-drift -- check-approved baseline.json candidate.json examples/migrations/approvals.json
```

The example accepts the documented rollback default change and keeps three
unapproved findings. Exit `0` means every finding is approved. Exit `1`
means a finding remains. Stale, duplicate or altered approval evidence
returns `2`. An approval is tied to the exact invocation, kind, field, and
before/after evidence. In an embedded gate use `apply_approvals` on the
original comparison report and retain both reports.

For a temporary exception add an `expires_on` date to the approval and pass
`--as-of YYYY-MM-DD` to the gate. The approval is valid through that date
and blocks the gate afterward. A missing policy date also blocks when an
expiring entry is present. Keep the comparison date explicit in CI so saved
evidence can be replayed under the same policy.

```sh
moon run --target wasm cmd/argv-drift -- check-approved baseline.json candidate.json examples/migrations/expiring-approvals.json --as-of 2027-01-31
```

Embedded callers use `Approval::with_expiry` and `apply_approvals_on`.

## Read results in a pull request or runbook

Put `--markdown` before `check`, `check-approved`, `check-releases` or
`verify-release-plan` to produce a review document:

```sh
moon run --target wasm cmd/argv-drift -- --markdown check baseline.json candidate.json > review.md
```

The document starts with the verdict and counts, groups findings by original
invocation, and includes before and after evidence for each change. Release
reviews show separate verdicts. Approval reviews show blocking findings first
and retain the original rationale for accepted changes. The chosen format
leaves the gate's exit status unchanged. Omitting the flag emits JSON for
automation. The renderer puts supplied argument and diagnostic text into
JSON code blocks so it does not become Markdown markup.

## Evidence and compatibility scope

Use `capture_stable` in the core package or either parser adapter to check
that a parser produces equivalent observations across repeated passes. The
first pass uses canonical case order, the second reverses the order, and
subsequent passes alternate. A change aborts capture with the offending
pass and comparison evidence. This uses the same compatibility semantics
as the release gate, including ignoring changes to rejection wording. The
call returns the first snapshot after all requested passes agree.

```sh
moon run --target wasm examples/migrations -- stable examples/migrations/cases.json
```

- Snapshots store the original invocation, the observable field set, and a
  versioned parser observation. Missing values and undeclared fields remain
  distinguishable. String, Boolean, Int32 and ordered positional values are
  supported. Reports retain old and new values and their sources.
- A comparison requires identical case IDs, argument strings, and field sets.
  Ordering of cases and observed fields is immaterial. Duplicate or unknown
  snapshot keys, unsupported types or versions, and invalid UTF-8 at the CLI
  boundary are diagnosed. Rejection codes are compared. Help, version and
  rejection wording may change without a compatibility finding.
- The verdict covers the supplied case suite and the fields it observes. Use
  fixtures with placeholders for passwords and tokens because argv and values
  are written verbatim to snapshots and reports.
- The library targets Wasm, Wasm-GC, JavaScript and native. File-based demo and
  gate commands target Wasm and native. The parser adapter accepts already
  tokenized argv. Shell expansion, environment acquisition and execution of
  commands are outside its interface.

## Verify a replacement command

Use `@capture.audit_migrations(candidate_app, baseline, rules)` to reparse
explicit replacements with the candidate. A rule names a captured case and
supplies zero-based token indices, an expected old token and a replacement.
Indices refer to the original argv. Stale or overlapping edits are errors.
A result is verified only when the candidate reproduces the recorded route,
observed values and value sources.

After producing `baseline.json` from the earlier example, run:

```sh
moon run --target wasm examples/migrations -- suggest baseline.json examples/migrations/rules.json
```

The report verifies that replacing the reassigned `-s` with `--steps` still
applies five migrations. The candidate rejects the proposed `--preview` spelling,
so the example returns exit `1` and retains the parser diagnostic. Only literal
one-token replacements are supported by this adapter entry point. See
[SOURCES.md](SOURCES.md) for dependencies and sample provenance.

### Verify migrations from separate build jobs

The release gate can also verify migration evidence without loading an
application parser. Generate the rewritten case suite, make the candidate
capture it, then verify that evidence against the baseline and the same rules.
The following commands reuse the published migration example's files:

```sh
moon run --target wasm cmd/argv-drift -- plan-migrations baseline.json examples/migrations/rules.json > rewritten.json
moon run --target wasm examples/migrations -- regressed rewritten.json > rewritten-candidate.json
moon run --target wasm cmd/argv-drift -- verify-migrations baseline.json examples/migrations/rules.json rewritten-candidate.json
```

The gate returns `1` for an unverified migration. Missing cases, extra cases,
and changes to the planned argv or observed fields return `2`. Embedded
callers use `plan_migrations`, `MigrationPlan::cases_json` and
`MigrationPlan::verify` for the same workflow.

For split or joined options, use a `span_migrations` rule document such as
[span-rules.json](examples/migrations/span-rules.json). It uses the same
planning and verification commands with
[span-cases.json](examples/migrations/span-cases.json) as the baseline suite.
Each span has a zero-based original index, a nonempty array of expected
tokens, and a replacement array. An empty replacement removes the span.
To add tokens next to an existing argument, include that argument in the
expected span and keep it in the replacement. Overlapping, out-of-range, or
stale spans are rejected. No shell parsing is involved.

## Use MoonBit's standard-library argparse

Import `cosettese/argv-drift/argparse` as `@capture` when the application
uses `moonbitlang/core/argparse` directly. Pass its actual `Command` to
`@capture.capture(command, cases, routes)`. Each entry in `routes` describes
the observed declarations at a selected command path. For the root command,
use an empty path. Include inherited globals that the suite observes.

```moonbit
let routes : Array[@capture.RouteFields] = [
  {
    route: ["deploy"],
    fields: {"target": Scalar, "label": RepeatedOption, "verbose": Counter},
  },
]
let snapshot = @capture.capture(command, cases, routes, env={"TARGET": "staging"})
```

The observation schema records the shape of declared but unset fields, which
the parser's result maps omit. Repeated option and positional values keep
their order. Source records follow argparse's field-level provenance, and
the environment is an explicit input. Ancestor-local arguments are outside
the selected command scope. The adapter reports missing routes, undeclared
observed values, and incompatible value shapes as errors. If a field no
longer exists on a route, omit it from that release's observation schema.

Run `moon test argparse --target wasm --deny-warn` for a runnable deployment
example covering an option rename, inherited verbosity, and an unsafe
migration that changes the destination's region.
