///|
fn safety_plan(
  pairs : Array[(String, String)],
) -> @argv_drift.MigrationPlan raise {
  let baseline = @argv_drift.capture(
    ["a", "b", "c"].map(id => { id, argv: [id], fields: [], }),
    (_, _) => Parsed(route=[], bindings=[]),
  )
  @argv_drift.plan_migrations(
    baseline,
    pairs.map(p => {
      case_id: p.0,
      edits: [{ index: 0, expected: p.0, replacement: p.1, }],
    }),
  )
}

///|
test "detect chains including cycles and collisions with untouched invocations" {
  let cycle = safety_plan([("b", "c"), ("a", "b"), ("c", "a")]).warnings()
  assert_eq(cycle.map(w => w.hazard), [
    ChainedRewrite,
    ChainedRewrite,
    ChainedRewrite,
  ])
  assert_eq(cycle.map(w => w.related), [["b"], ["c"], ["a"]])
  let merge = safety_plan([("a", "c"), ("b", "c")]).warnings()
  assert_eq(merge.map(w => w.related), [["b", "c"], ["a", "c"]])
  assert_true(safety_plan([("a", "a b"), ("b", "")]).warnings().is_empty())
}

///|
test "literal tail changes distinguish empty segments, empty tails and missing separators" {
  let argv = ["cmd", "--", ""]
  let base = @argv_drift.capture([{ id: "old", argv, fields: [], }], (_, _) => {
    Parsed(route=[], bindings=[])
  })
  for replacement in [[], ["cmd"], ["cmd", "--"], ["new", "--", ""]] {
    let plan = @argv_drift.plan_migration_spans(base, [
      { case_id: "old", spans: [{ index: 0, expected: argv, replacement, }], },
    ])
    let before = plan.cases_json().stringify()
    let risks = plan.warnings().map(w => w.hazard)
    assert_eq(risks.contains(EmptyInvocation), replacement.is_empty())
    assert_eq(risks.contains(LiteralTailChanged), replacement.length() != 3)
    assert_eq(before, plan.cases_json().stringify())
  }
}
