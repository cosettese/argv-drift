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
