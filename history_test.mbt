///|
test "chronology separates persistent, changed, restored and recurring drift" {
  let make = (label : String, route : String) => {
    let snapshot = @argv_drift.capture(
      [{ id: "case", argv: [], fields: [], }],
      (_, _) => Parsed(route=[route], bindings=[]),
    )
    @argv_drift.ReleaseBaseline::{ release: label, snapshot, }
  }
  let a = make("z", "home")
  let b = make("a", "other")
  let series = [
    a,
    b,
    make("2", "other"),
    make("3", "third"),
    make("4", "home"),
    make("5", "third"),
  ]
  let result = @argv_drift.trace_releases(series)
  assert_eq(result.initial, "z")
  assert_eq(result.steps[0].introduced, ["case"])
  assert_true(result.steps[1].changes.compatible())
  assert_eq(result.steps[1].active, ["case"])
  assert_true(result.steps[2].recurring.is_empty())
  assert_false(result.steps[2].changes.compatible())
  assert_eq(result.steps[3].restored, ["case"])
  assert_eq(result.steps[4].recurring, ["case"])
  assert_eq(
    result.to_json().stringify(),
    @argv_drift.trace_releases(series).to_json().stringify(),
  )
  let wrong = @argv_drift.capture([{ id: "other", argv: [], fields: [], }], (
    _,
    _,
  ) => Help)
  for invalid in [[], [a], [a, a], [a, { ..b, snapshot: wrong, }]] {
    try @argv_drift.trace_releases(invalid) catch {
      @argv_drift.AuditError::Invalid(..) => ()
    } noraise {
      _ => fail("invalid history")
    }
  }
}
