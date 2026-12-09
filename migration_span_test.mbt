///|
test "spans can split, collapse and delete using original coordinates" {
  let baseline = @argv_drift.capture(
    [
      {
        id: "deploy",
        argv: ["deploy", "--region=east", "-n", "2", "--legacy", "a b"],
        fields: [],
      },
    ],
    (_, _) => Parsed(route=["deploy"], bindings=[]),
  )
  let spans : Array[@argv_drift.TokenSpan] = [
    { index: 4, expected: ["--legacy"], replacement: [], },
    { index: 2, expected: ["-n", "2"], replacement: ["--count=2"], },
    {
      index: 1,
      expected: ["--region=east"],
      replacement: ["--region", "east"],
    },
  ]
  let plan = @argv_drift.plan_migration_spans(baseline, [
    { case_id: "deploy", spans, },
  ])
  let suite = @argv_drift.cases_from_json(plan.cases_json().stringify())
  assert_eq(suite[0].argv, ["deploy", "--region", "east", "--count=2", "a b"])
  let candidate = @argv_drift.capture(suite, (_, _) => {
    Parsed(route=["deploy"], bindings=[])
  })
  let result = plan.verify(candidate)
  assert_true(result[0].verified())
  assert_eq(
    @argv_drift.plan_migration_spans(baseline, [
      { case_id: "deploy", spans: spans.rev(), },
    ])
    .cases_json()
    .stringify(),
    plan.cases_json().stringify(),
  )
}

///|
test "overlapping, stale, unanchored and out of range spans fail" {
  let baseline = @argv_drift.capture(
    [{ id: "move", argv: ["a", "a"], fields: [], }],
    (_, _) => Parsed(route=[], bindings=[]),
  )
  let cut : @argv_drift.TokenSpan = {
    index: 0,
    expected: ["a"],
    replacement: [],
  }
  let invalid : Array[Array[@argv_drift.TokenSpan]] = [
    [cut, cut],
    [{ ..cut, index: 2147483647, }],
    [{ ..cut, index: 1, expected: ["a", "a"], }],
    [{ ..cut, expected: ["stale"], }],
    [{ ..cut, expected: [], }],
    [{ ..cut, replacement: ["a\u0000"], }],
    [cut, { ..cut, index: 1, replacement: ["a", "a"], }],
  ]
  for spans in invalid {
    try
      @argv_drift.plan_migration_spans(baseline, [{ case_id: "move", spans, }])
    catch {
      @argv_drift.AuditError::Invalid(..) => ()
    } noraise {
      _ => fail("invalid span plan was accepted")
    }
  }
  assert_eq(
    @argv_drift.cases_from_json(
      @argv_drift.plan_migration_spans(baseline, [
        { case_id: "move", spans: [cut], },
      ])
      .cases_json()
      .stringify(),
    )[0].argv,
    ["a"],
  )
}
