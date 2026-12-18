///|
test "an outcome reduction must preserve both the route and rejection message" {
  let input : @argv_drift.Case = {
    id: "preview",
    argv: ["up", "x", "x", "--preview"],
    fields: [],
  }
  let old : (ArrayView[String], ArrayView[String]) -> @argv_drift.Observation raise = (
    args : ArrayView[String],
    _,
  ) => {
    @argv_drift.Observation::Parsed(
      route=if args.contains("up") { ["up"] } else { ["down"] },
      bindings=[],
    )
  }
  let new : (ArrayView[String], ArrayView[String]) -> @argv_drift.Observation raise = (
    args : ArrayView[String],
    _,
  ) => {
    @argv_drift.Observation::Rejected(
      code="invalid",
      message=if args.contains("--preview") { "preview" } else { "other" },
    )
  }
  let target = @argv_drift.compare(
      @argv_drift.capture([input], old),
      @argv_drift.capture([input], new),
    ).findings[0]
  let result = @argv_drift.minimize_regression(input, target, old, new)
  assert_eq(result.kept_indices, [0, 3])
  assert_true(result.complete)
  assert_eq(
    result.to_json().stringify(),
    @argv_drift.minimize_regression(input, target, old, new)
    .to_json()
    .stringify(),
  )
  for budget in [0, -1] {
    try
      @argv_drift.minimize_regression(input, target, old, new, budget~)
    catch {
      @argv_drift.AuditError::Invalid(..) => ()
      _ => fail("unexpected error")
    } noraise {
      _ => fail("invalid budget accepted")
    }
  }
}

///|
test "callback failure interrupts reduction and a retry can reach empty argv" {
  let input : @argv_drift.Case = { id: "switch", argv: ["x", "x"], fields: [], }
  let old : (ArrayView[String], ArrayView[String]) -> @argv_drift.Observation raise = (
    _,
    _,
  ) => @argv_drift.Observation::Help
  let new : (ArrayView[String], ArrayView[String]) -> @argv_drift.Observation raise = (
    _,
    _,
  ) => @argv_drift.Observation::Version
  let target = @argv_drift.compare(
      @argv_drift.capture([input], old),
      @argv_drift.capture([input], new),
    ).findings[0]
  try
    @argv_drift.minimize_regression(input, target, old, (args, _) => {
      if args.is_empty() {
        raise @argv_drift.AuditError::Invalid(at="callback", reason="offline")
      }
      Version
    })
  catch {
    @argv_drift.AuditError::Invalid(at="callback", ..) => ()
    _ => fail("callback error replaced")
  } noraise {
    _ => fail("callback error lost")
  }
  let result = @argv_drift.minimize_regression(
    input,
    target,
    old,
    new,
    budget=2,
  )
  assert_true(result.complete)
  assert_true(result.reduced.argv.is_empty())
  assert_eq(result.attempts, 2)
}
