///|
fn plan_snapshot(
  inputs : Array[(String, Array[String])],
) -> @argv_drift.Snapshot raise {
  let fields = ["a", "b", "c", "d", "e", "f"]
  let cases : Array[@argv_drift.Case] = inputs.map(pair => {
    id: pair.0,
    argv: pair.1,
    fields,
  })
  @argv_drift.capture(cases, (args, _) => {
    if args.contains("help") {
      return Help
    }
    Parsed(
      route=["deploy"],
      bindings=fields.map(name => {
        name,
        value: Flag(args.contains(name)),
        source: if args.contains(name) {
          Some(Argv)
        } else {
          Some(Default)
        },
      }),
    )
  })
}

///|
test "backward pruning removes a redundant first pick and preserves old cases" {
  let base = plan_snapshot([("help", ["help"]), ("base", [])])
  let inputs = [
    ("first", ["a", "b", "c", "d"]),
    ("left", ["a", "b", "e"]),
    ("right", ["c", "d", "f"]),
    ("bad", ["help"]),
  ]
  let targets : Array[@argv_drift.CoverageTarget] = [
    {
      route: ["deploy"],
      fields: ["a", "b", "c", "d", "e", "f"],
      defaults: [],
      together: [],
    },
  ]
  let plan = @argv_drift.plan_coverage(base, plan_snapshot(inputs), targets)
  assert_eq(plan.added, ["left", "right"])
  assert_eq(plan.skipped, ["bad", "first"])
  assert_eq(plan.suite.map(c => c.id), ["base", "help", "left", "right"])
  assert_eq(plan.projected.non_parsed, ["help"])
  assert_true(plan.projected.missing().is_empty())
  assert_eq(
    plan.to_json().stringify(),
    @argv_drift.plan_coverage(base, plan_snapshot(inputs.rev()), targets)
    .to_json()
    .stringify(),
  )
  let replay = plan_snapshot(plan.suite.map(c => (c.id, c.argv)))
  assert_eq(
    @argv_drift.analyze_coverage(replay, targets).to_json().stringify(),
    plan.projected.to_json().stringify(),
  )
  assert_true(
    @argv_drift.plan_coverage(replay, plan_snapshot(inputs), targets).added.is_empty(),
  )
  assert_eq(
    @argv_drift.cases_from_json(
      @argv_drift.cases_to_json(plan.suite).stringify(),
    ),
    plan.suite,
  )
}

///|
test "prefer shorter then lexical id and leave unreachable combinations visible" {
  let targets : Array[@argv_drift.CoverageTarget] = [
    {
      route: ["deploy"],
      fields: ["a", "b"],
      defaults: ["b"],
      together: [["a", "b"]],
    },
  ]
  let base = plan_snapshot([("base", [])])
  let pool = plan_snapshot([
    ("a", ["a", "extra"]),
    ("z", ["a"]),
    ("b", ["a"]),
    ("base", []),
  ])
  let plan = @argv_drift.plan_coverage(base, pool, targets)
  assert_eq(plan.added, ["b"])
  assert_eq(plan.projected.missing().map(g => g.kind), [
    ExplicitField,
    Combination,
  ])
  assert_eq(plan.before.missing().length(), 3)
}

///|
test "refuse conflicting IDs even outside goals and recover" {
  let targets = [coverage_spec()]
  let base = plan_snapshot([("shared", [])])
  let changed = @argv_drift.capture(
    [{ id: "shared", argv: [], fields: ["a", "b", "c", "d", "e", "f"], }],
    (_, _) => Help,
  )
  for pool in [changed, plan_snapshot([("shared", ["a"])])] {
    try @argv_drift.plan_coverage(base, pool, targets) catch {
      @argv_drift.AuditError::Invalid(..) => ()
    } noraise {
      _ => fail("accepted conflict")
    }
  }
  assert_eq(@argv_drift.plan_coverage(base, base, targets).skipped, ["shared"])
}
