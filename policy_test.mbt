///|
test "case thresholds tighten without removing nonblocking evidence" {
  let cases : Array[@argv_drift.Case] = ["a", "b", "c"].map(id => {
    id,
    argv: [id],
    fields: [],
  })
  let old = @argv_drift.capture(cases, (_, _) => Help)
  let new = @argv_drift.capture(cases, (args, _) => {
    if args[0] == "c" {
      Help
    } else {
      Version
    }
  })
  let policy = @argv_drift.RiskPolicy::from_json(
    (
      #|{"cases":{"c":"review","b":"high"},"threshold":"critical"}
    ),
  )
  let encoded = policy.to_json().stringify()
  let report = @argv_drift.RiskPolicy::from_json(encoded).evaluate(old, new)
  assert_false(report.passes())
  assert_eq(report.decisions.map(d => d.blocking), [false, true])
  assert_eq(report.decisions.map(d => d.overridden), [false, true])
  assert_true(policy.evaluate(old, old).passes())
  assert_eq(
    policy.evaluate(old, new).to_json().stringify(),
    report.to_json().stringify(),
  )
  let stale = @argv_drift.RiskPolicy::from_json(
    (
      #|{"threshold":"critical","cases":{"missing":"high"}}
    ),
  )
  try stale.evaluate(old, old) catch {
    @argv_drift.AuditError::Invalid(..) => ()
  } noraise {
    _ => fail("ignored stale ID")
  }
}

///|
test "policy rejects weakening, duplicates, missing keys and unsupported values" {
  for
    cases in [
      "{\"x\":\"critical\"}", "{\"x\":\"review\",\"x\":\"review\"}", "{\"\":\"high\"}",
      "{\"x\":\"skip\"}", "null", "{},\"extra\":1",
    ] {
    try
      @argv_drift.RiskPolicy::from_json(
        "{\"threshold\":\"high\",\"cases\":" + cases + "}",
      )
    catch {
      @argv_drift.AuditError::Invalid(..) => ()
    } noraise {
      _ => fail(cases)
    }
  }
  try @argv_drift.RiskPolicy::from_json("{}") catch {
    @argv_drift.AuditError::Invalid(..) => ()
  } noraise {
    _ => fail("missing fields")
  }
}
