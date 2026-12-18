///|
test "freeze probes for replay across cmder releases" {
  let app = cli_app(false)
  let cases = @cmder.boundary_cases(app)
  assert_eq(
    @drift.cases_from_json(@drift.cases_to_json(cases).stringify()),
    cases,
  )
  assert_eq(@cmder.boundary_cases(app, limit=cases.length()), cases)
  let old = @cmder.capture(app, cases)
  let coverage = @drift.analyze_coverage(
    old,
    @cmder.coverage_targets(app, pairwise=true),
  )
  assert_true(coverage.missing().is_empty(), msg=coverage.to_json().stringify())
  assert_true(!coverage.non_parsed.is_empty())
  assert_false(
    @drift.compare(old, @cmder.capture(cli_app(true), cases)).compatible(),
  )
  for
    argv in [
      ["deploy", "--project", ""],
      ["deploy", "--count=2147483648"],
      ["deploy", "--project", "first", "--project", "second"],
      ["deploy", "--", "--literal"],
      ["deploy", "--count"],
    ] {
    assert_true(cases.iter().any(c => c.argv == argv), msg=argv.join(" "))
  }
}

///|
test "limits reject rather than truncate and the next generation recovers" {
  let app = cli_app(false)
  let count = @cmder.boundary_cases(app).length()
  for limit in [0, count - 1] {
    try @cmder.boundary_cases(app, limit~) catch {
      @drift.AuditError::Invalid(..) => ()
    } noraise {
      _ => fail("expected limit error")
    }
  }
  assert_eq(@cmder.boundary_cases(app).length(), count)
}
