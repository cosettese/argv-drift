///|
test "generated strings catch short-option reassignment and removal without dispatch" {
  let old = cli_app(false)
  let same = @cmder.audit_spellings(old, old, limit=10)
  assert_true(same.passes())
  assert_eq(same.checks.length(), 10)
  let drift = @cmder.audit_spellings(old, cli_app(true))
  assert_false(drift.passes())
  assert_true(drift.checks.iter().all(pair => !pair.verified()))
  assert_eq(
    drift.checks.filter(pair => pair.findings.length() == 2).length(),
    5,
  )
  assert_eq(
    drift.to_json().stringify(),
    @cmder.audit_spellings(old, cli_app(true)).to_json().stringify(),
  )
  for limit in [0, 9] {
    try @cmder.audit_spellings(old, old, limit~) catch {
      @drift.AuditError::Invalid(..) => ()
      _ => fail("wrong limit error")
    } noraise {
      _ => fail("partial generation")
    }
  }
}

///|
test "required seeds, numeric boundaries and booleans yield real pairs" {
  let old = @cli.cli(
    name="test",
    options=[
      @cli.string("tenant", required=true),
      @cli.int("count", short='n'),
      @cli.bool("force", short='f'),
    ],
    run=_ => fail("handler"),
  )
  let result = @cmder.audit_spellings(old, old)
  assert_true(result.passes())
  assert_eq(result.checks.length(), 6)
  assert_true(
    result.checks.iter().all(pair => pair.candidate_argv.contains("--tenant")),
  )
  assert_true(
    result.checks
    .iter()
    .any(pair => pair.candidate_argv.contains("-2147483648")),
  )
  let empty = @cli.cli(name="test", run=_ => fail("handler"))
  try @cmder.audit_spellings(empty, old) catch {
    @drift.AuditError::Invalid(..) => ()
    _ => fail("wrong error")
  } noraise {
    _ => fail("vacuous pass")
  }
}
