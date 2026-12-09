///|
test "release matrix identifies older consumers and has canonical output order" {
  let cases : Array[@argv_drift.Case] = [
    { id: "legacy", argv: ["-p"], fields: [], },
  ]
  let oldest = @argv_drift.capture(cases, (_, _) => {
    Parsed(route=["print"], bindings=[])
  })
  let newer = @argv_drift.capture(cases, (_, _) => {
    Parsed(route=["preview"], bindings=[])
  })
  let entries : Array[@argv_drift.ReleaseBaseline] = [
    { release: "v2", snapshot: newer, },
    { release: "v1", snapshot: oldest, },
  ]
  let matrix = @argv_drift.compare_releases(entries, newer)
  assert_false(matrix.compatible())
  assert_eq(matrix.reviews[0].release, "v1")
  assert_eq(matrix.reviews[0].report.findings[0].kind, RouteChanged)
  assert_true(matrix.reviews[1].report.compatible())
  assert_eq(
    matrix.to_json().stringify(),
    @argv_drift.compare_releases(entries.rev(), newer).to_json().stringify(),
  )
}

///|
test "release matrix rejects ambiguous or incomparable evidence" {
  let snapshot = @argv_drift.capture(
    [{ id: "existing", argv: [], fields: [], }],
    (_, _) => Help,
  )
  let different = @argv_drift.capture([{ id: "new", argv: [], fields: [], }], (
    _,
    _,
  ) => Help)
  let entry : @argv_drift.ReleaseBaseline = { release: "stable", snapshot, }
  let attempts = [[], [entry, entry], [{ ..entry, snapshot: different, }]]
  for entries in attempts {
    try @argv_drift.compare_releases(entries, snapshot) catch {
      @argv_drift.AuditError::Invalid(at~, ..) =>
        assert_true(at.contains("release"))
    } noraise {
      _ => fail("invalid matrix got a verdict")
    }
  }
  assert_true(@argv_drift.compare_releases([entry], snapshot).compatible())
}

///|
test "release plan combines fields without comparing fields absent from a baseline" {
  let v1 = @argv_drift.capture(
    [{ id: "shared", argv: ["deploy"], fields: ["profile"], }],
    (_, _) => {
      Parsed(route=["deploy"], bindings=[
        { name: "profile", value: Text(Some("prod")), source: Some(Default), },
      ])
    },
  )
  let v2 = @argv_drift.capture(
    [
      { id: "shared", argv: ["deploy"], fields: ["region"], },
      { id: "new", argv: ["preview"], fields: [], },
    ],
    (argv, _) => {
      if argv[0] == "preview" {
        Help
      } else {
        Parsed(route=["deploy"], bindings=[
          { name: "region", value: Text(Some("east")), source: Some(Default), },
        ])
      }
    },
  )
  let baselines : Array[@argv_drift.ReleaseBaseline] = [
    { release: "v2", snapshot: v2, },
    { release: "v1", snapshot: v1, },
  ]
  let plan = @argv_drift.plan_releases(baselines)
  let serialized = plan.cases_json().stringify()
  assert_eq(
    @argv_drift.plan_releases(baselines.rev()).cases_json().stringify(),
    serialized,
  )
  let suite = @argv_drift.cases_from_json(serialized)
  let combined = @argv_drift.capture(suite, (argv, _) => {
    if argv[0] == "preview" {
      Help
    } else {
      Parsed(route=["deploy"], bindings=[
        { name: "region", value: Text(Some("west")), source: Some(Default), },
        { name: "profile", value: Text(Some("prod")), source: Some(Default), },
      ])
    }
  })
  let matrix = plan.verify(combined)
  assert_true(matrix.reviews[0].report.compatible())
  assert_eq(matrix.reviews[1].report.findings[0].field, Some("region"))
  try plan.verify(v2) catch {
    @argv_drift.AuditError::Invalid(at~, ..) =>
      assert_true(at.contains("/fields"))
  } noraise {
    _ => fail("incomplete candidate field coverage was accepted")
  }
}

///|
test "the same case ID cannot denote different commands across releases" {
  let v1 = @argv_drift.capture(
    [{ id: "same", argv: ["deploy"], fields: [], }],
    (_, _) => Help,
  )
  let v2 = @argv_drift.capture(
    [{ id: "same", argv: ["publish"], fields: [], }],
    (_, _) => Help,
  )
  try
    @argv_drift.plan_releases([
      { release: "v1", snapshot: v1, },
      { release: "v2", snapshot: v2, },
    ])
  catch {
    @argv_drift.AuditError::Invalid(at~, reason~) => {
      assert_true(at.contains("/argv"))
      assert_true(reason.contains("v2"))
    }
  } noraise {
    _ => fail("conflicting source evidence was accepted")
  }
}
