# Changelog

## 0.1.4

- Classify an explicit value that moves to another field as a possible
  rebinding. Swapped options or operands now block the `critical` gate
  and critical case policies. Other thresholds already blocked them.
- Reject approval reasons that contain only Unicode whitespace, such as
  full-width or no-break spaces.
- Give each coverage goal an independent route, so editing one goal of a
  report no longer changes the others.

## 0.1.3

- Align the packaged README and registry probe with the module version.
  Check the extracted archive before publishing and verify the exact
  registry version from a fresh consumer after publication.

## 0.1.2

- Give each contextual approval draft entry an independent copy of the
  invocation and observations. Editing one entry no longer changes another
  entry for the same command. The serialized format is unchanged.

## 0.1.1

- Isolate approved evidence from the original finding and from JSON exports.
  Editing a report or approval export no longer changes which values pass.
- Exercise the published module from an empty consumer and demonstrate
  per-command migration risks using live parser results.

## 0.1.0

- Classify risk, review context-bound approvals and measure capture coverage.
- Generate bounded cmder suites and reduce regressions by replaying both parsers.
- Extend retained cases with selected coverage probes and trace drift over time.
- Flag migration hazards and enforce stricter thresholds for selected cases.
- Exercise short-option equivalence with generated cmder invocations.
- Verify the CLI identifier, source revision, collector identifier, and
  canonical case-suite SHA-256 before comparing evidence.
- Run independent release and candidate captures through a reusable GitHub
  Actions workflow, with a Markdown summary and downloadable JSON report.

- Capture real CLI parser observations through the core API, cmder, or
  MoonBit's standard-library argparse. Repeated capture can detect
  order-dependent results before a snapshot becomes a baseline.
- Compare command routes, argument bindings, value sources, and parser
  outcomes. Reuse one candidate capture across different supported suites.
- Verify explicit token migrations, including splitting, combining, and
  removing arguments, against candidate parser evidence.
- Approve specific changes using exact evidence and a reason, with an
  optional expiry date evaluated on a supplied policy day.
- Emit JSON for build gates or grouped Markdown for review. The source
  archive is verified from a separate consumer workspace.
