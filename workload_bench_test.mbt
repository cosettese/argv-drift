///|
fn workload(size : Int32, changed : Bool) -> @argv_drift.Snapshot raise {
  let cases : Array[@argv_drift.Case] = Array::makei(size, i => {
    id: "job/" + i.to_string(),
    argv: [
      "ship",
      if i % 10 == 0 {
        "scheduled"
      } else {
        "manual"
      },
      i.to_string(),
    ],
    fields: ["retries", "region"],
  })
  @argv_drift.capture(cases, (argv, _) => {
    let scheduled = argv[1] == "scheduled"
    Parsed(route=["ship"], bindings=[
      {
        name: "retries",
        value: Integer(Some(if scheduled && changed { 2 } else { 1 })),
        source: Some(if scheduled { Default } else { Argv }),
      },
      { name: "region", value: Text(Some("north")), source: Some(Argv), },
    ])
  })
}

///|
test "bench release workloads" (it : @bench.T) {
  let targets : Array[@argv_drift.CoverageTarget] = [
    {
      route: ["ship"],
      fields: ["region", "retries"],
      defaults: ["retries"],
      together: [["region", "retries"]],
    },
  ]
  let seed = workload(1, false)
  for size in [100, 1000, 10000] {
    let base = workload(size, false)
    let next = workload(size, true)
    let series : Array[@argv_drift.ReleaseBaseline] = [
      { release: "original", snapshot: base, },
      { release: "updated", snapshot: next, },
      { release: "rollback", snapshot: base, },
      { release: "repeated", snapshot: next, },
    ]
    let expected = size / 10
    let report = @argv_drift.compare(base, next)
    assert_eq(report.checked_cases, size)
    assert_eq(report.findings.length(), expected)
    let plan = @argv_drift.plan_coverage(seed, base, targets)
    assert_eq(plan.added.length(), 1)
    assert_eq(plan.projected.goals.length(), 5)
    assert_true(plan.projected.missing().is_empty())
    let history = @argv_drift.trace_releases(series)
    assert_eq(history.steps[1].restored.length(), expected)
    assert_eq(history.steps[2].recurring.length(), expected)
    it.bench(name="compare/\{size}", fn() {
      it.keep(try! @argv_drift.compare(base, next))
    })
    it.bench(name="plan/\{size}", fn() {
      it.keep(try! @argv_drift.plan_coverage(seed, base, targets))
    })
    it.bench(name="history/\{size}", fn() {
      it.keep(try! @argv_drift.trace_releases(series))
    })
  }
}
