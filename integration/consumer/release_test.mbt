///|
fn release_cli(changed : Bool) -> @cmder.CliApp raise @cmder.CliError {
  @cmder.cli(
    name="uploader",
    options=[
      @cmder.string("account"),
      @cmder.string("region", short=if changed { 'r' } else { 's' }),
      @cmder.string("storage", short=if changed { 's' } else { 'r' }),
      @cmder.int("attempts", default=if changed { 2 } else { 1 }),
    ],
    run=_ => fail("unexpected dispatch"),
  )
}

///|
test "consumer extends a suite and reproduces an alias regression through packaged APIs" {
  let old = release_cli(false)
  let new = release_cli(true)
  let seed : Array[@drift.Case] = [
    {
      id: "nightly.eu/資料",
      argv: ["-s", "north west"],
      fields: ["region", "storage", "attempts"],
    },
  ]
  let base = @cmder_capture.capture(old, seed)
  let pool = @cmder_capture.capture(old, @cmder_capture.boundary_cases(old))
  let goals = @cmder_capture.coverage_targets(old, pairwise=true)
  let plan = @drift.plan_coverage(base, pool, goals)
  assert_false(plan.before.missing().is_empty())
  let replay = @drift.cases_from_json(
    @drift.cases_to_json(plan.suite).stringify(),
  )
  let before = @cmder_capture.capture(old, replay)
  assert_true(@drift.analyze_coverage(before, goals).missing().is_empty())
  let after = @cmder_capture.capture(new, replay)
  let history = @drift.trace_releases([
    { release: "old", snapshot: before, },
    { release: "new", snapshot: after, },
    { release: "revert", snapshot: before, },
  ])
  assert_true(history.steps[1].restored.contains(seed[0].id))
  let policy = @drift.RiskPolicy::from_json(
    (
      #|{"threshold":"critical","cases":{"nightly.eu/資料":"high"}}
    ),
  )
  let review = policy.evaluate(before, after)
  assert_false(review.passes())
  assert_eq(
    review.decisions
    .filter(d => {
      d.risk.reason == PossibleRebinding && d.risk.finding.case_id == seed[0].id
    })
    .length(),
    2,
  )
  assert_true(policy.evaluate(before, before).passes())
  assert_false(@cmder_capture.audit_spellings(old, new).passes())
}

///|
test "consumer verifies a targeted repair without overlooking a default regression" {
  let old = release_cli(false)
  let new = release_cli(true)
  let input : @drift.Case = {
    id: "backup",
    argv: ["--account", "logs", "-s", "north"],
    fields: ["region", "attempts", "storage", "account"],
  }
  let base = @cmder_capture.capture(old, [input])
  let changed = @drift.compare(base, @cmder_capture.capture(new, [input]))
  guard changed.findings.filter(f => f.field == Some("region")) is [target] else {
    fail("expected region change")
  }
  let reduced = @cmder_capture.minimize_regression(old, new, input, target)
  assert_true(reduced.complete)
  assert_eq(reduced.reduced.argv, ["-s", "north"])
  let plan = @drift.plan_migrations(base, [
    {
      case_id: "backup",
      edits: [{ index: 2, expected: "-s", replacement: "--region", }],
    },
  ])
  assert_true(plan.warnings().is_empty())
  let proposed = @drift.cases_from_json(plan.cases_json().stringify())
  let result = plan.verify(@cmder_capture.capture(new, proposed))
  assert_false(result[0].verified())
  assert_eq(result[0].findings.map(f => f.field), [Some("attempts")])
}
