///|
test "invalid rules are rejected before the candidate parser runs" {
  let baseline = @argv_drift.capture(
    [{ id: "apply", argv: ["run", "-n", "7"], fields: [], }],
    (_, _) => Parsed(route=["run"], bindings=[]),
  )
  let edit : @argv_drift.TokenEdit = {
    index: 1,
    expected: "-n",
    replacement: "--number",
  }
  let valid : @argv_drift.MigrationRule = { case_id: "apply", edits: [edit], }
  let mut calls = 0
  for
    rules in [
      [],
      [valid, valid],
      [{ ..valid, case_id: "missing", }],
      [{ ..valid, edits: [{ ..edit, expected: "--old", }], }],
      [{ ..valid, edits: [{ ..edit, index: -1, }], }],
      [{ ..valid, edits: [{ ..edit, index: 3, }], }],
      [{ ..valid, edits: [edit, edit], }],
      [{ ..valid, edits: [{ ..edit, replacement: "-n", }], }],
      [{ ..valid, edits: [{ ..edit, replacement: "\u0000", }], }],
    ] {
    try
      @argv_drift.audit_migrations(baseline, rules, (_, _) => {
        calls += 1
        Parsed(route=["run"], bindings=[])
      })
    catch {
      @argv_drift.AuditError::Invalid(..) => ()
      error => fail("\{error}")
    } noraise {
      _ => fail("accepted an invalid migration")
    }
  }
  assert_eq(calls, 0)
  let result = @argv_drift.audit_migrations(baseline, [valid], (argv, _) => {
    assert_eq(argv.to_owned(), ["run", "--number", "7"])
    Parsed(route=["run"], bindings=[])
  })
  assert_true(result[0].verified())
  assert_eq(result[0].original_argv, ["run", "-n", "7"])
}

///|
test "a parsing replacement can still fail because it changes a value source" {
  let cases : Array[@argv_drift.Case] = [
    { id: "run", argv: ["-n", "7"], fields: ["number"], },
  ]
  let baseline = @argv_drift.capture(cases, (_, _) => {
    Parsed(route=[], bindings=[
      { name: "number", value: Integer(Some(7)), source: Some(Argv), },
    ])
  })
  let rules = @argv_drift.migration_rules_from_json(
    "{\"migrations\":[{\"case_id\":\"run\",\"edits\":[{\"index\":0,\"expected\":\"-n\",\"replacement\":\"--number\"}]}]}",
  )
  let result = @argv_drift.audit_migrations(baseline, rules, (_, _) => {
    Parsed(route=[], bindings=[
      { name: "number", value: Integer(Some(7)), source: Some(Default), },
    ])
  })
  assert_false(result[0].verified())
  assert_eq(result[0].findings[0].kind, BindingChanged)
}

///|
test "offline migration plans require evidence for the exact rewritten invocation" {
  let baseline = @argv_drift.capture(
    [{ id: "deploy", argv: ["-p", "prod"], fields: [], }],
    (_, _) => Parsed(route=["deploy"], bindings=[]),
  )
  let plan = @argv_drift.plan_migrations(baseline, [
    {
      case_id: "deploy",
      edits: [{ index: 0, expected: "-p", replacement: "--profile", }],
    },
  ])
  let document = plan.cases_json().stringify()
  let cases = @argv_drift.cases_from_json(document)
  assert_eq(cases[0].argv, ["--profile", "prod"])
  let wrong = @argv_drift.capture(
    [{ ..cases[0], argv: ["--profile", "dev"], }],
    (_, _) => Parsed(route=["deploy"], bindings=[]),
  )
  try plan.verify(wrong) catch {
    @argv_drift.AuditError::Invalid(at~, ..) =>
      assert_true(at.contains("/argv"))
  } noraise {
    _ => fail("accepted evidence for different argv")
  }
  let captured = @argv_drift.capture(cases, (_, _) => {
    Parsed(route=["deploy"], bindings=[])
  })
  let reread = @argv_drift.Snapshot::from_json(captured.to_json().stringify())
  assert_true(plan.verify(reread)[0].verified())
  assert_eq(plan.cases_json().stringify(), document)
}
