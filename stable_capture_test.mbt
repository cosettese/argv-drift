///|
test "stable capture detects a parser whose results depend on a previous invocation" {
  let suite : Array[@argv_drift.Case] = [
    { id: "a", argv: ["status"], fields: [], },
    { id: "b", argv: ["deploy"], fields: [], },
  ]
  let mut previous = ""
  try
    @argv_drift.capture_stable(suite, (argv, _) => {
      let route = if previous == "" { argv[0] } else { previous }
      previous = argv[0]
      Parsed(route=[route], bindings=[])
    })
  catch {
    @argv_drift.AuditError::Invalid(at~, reason~) => {
      assert_eq(at, "capture pass 2")
      assert_true(reason.contains("route_changed"))
      assert_true(reason.contains("\"case_id\":\"a\""))
    }
    error => fail("\{error}")
  } noraise {
    _ => fail("capture accepted order-dependent observations")
  }
  let clean = @argv_drift.capture_stable(suite, (argv, _) => {
    Parsed(route=argv.to_owned(), bindings=[])
  })
  let single = @argv_drift.capture(suite, (argv, _) => {
    Parsed(route=argv.to_owned(), bindings=[])
  })
  assert_eq(clean.to_json().stringify(), single.to_json().stringify())
}

///|
test "stable capture validates pass counts before parsing and compares rejection codes" {
  let cases : Array[@argv_drift.Case] = [
    { id: "rejection", argv: [], fields: [], },
  ]
  let mut evaluations = 0
  for count in [0, 1, 17] {
    try
      @argv_drift.capture_stable(
        cases,
        (_, _) => {
          evaluations += 1
          Help
        },
        passes=count,
      )
    catch {
      @argv_drift.AuditError::Invalid(at~, ..) =>
        assert_eq(at, "capture passes")
      error => fail("\{error}")
    } noraise {
      _ => fail("unsupported pass count was accepted")
    }
  }
  assert_eq(evaluations, 0)
  let snapshot = @argv_drift.capture_stable(
    cases,
    (_, _) => {
      evaluations += 1
      Rejected(
        code="missing_required",
        message="diagnostic wording \{evaluations}",
      )
    },
    passes=3,
  )
  assert_eq(evaluations, 3)
  assert_true(snapshot.to_json().stringify().contains("diagnostic wording 1"))
}
