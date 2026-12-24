///|
fn ordered_examples(ids : Array[String]) -> @argv_drift.Snapshot raise {
  @argv_drift.capture(ids.map(id => { id, argv: [id], fields: [], }), (_, _) => {
    Help
  })
}

///|
test "comparison preserves diagnostic order across all nonempty candidate subsets" {
  let ids = ["a", "b", "c", "d", "e", "f", "g"]
  let required = ["b", "d", "f"]
  let base = ordered_examples(required.rev())
  for mask in 1..<128 {
    let actual = []
    for i, id in ids {
      if (mask & (1 << i)) != 0 {
        actual.push(id)
      }
    }
    let candidate = ordered_examples(actual.rev())
    let missing = required.iter().find_first(id => !actual.contains(id))
    let extra = actual.iter().find_first(id => !required.contains(id))
    let expected = match (missing, extra) {
      (Some(id), _) => Some("missing case " + Json::string(id).stringify())
      (_, Some(id)) => Some("unexpected case " + Json::string(id).stringify())
      _ => None
    }
    try @argv_drift.compare(base, candidate) catch {
      @argv_drift.AuditError::Invalid(at~, reason~) => {
        assert_eq(at, "candidate cases")
        assert_eq(Some(reason), expected)
      }
    } noraise {
      report => {
        assert_eq(expected, None)
        assert_true(report.compatible())
      }
    }
  }
}

///|
test "an earlier extra ID cannot hide changed arguments" {
  let base = ordered_examples(["b", "資料"])
  let next = @argv_drift.capture(
    [
      { id: "a", argv: [], fields: [], },
      { id: "b", argv: ["changed"], fields: [], },
    ],
    (_, _) => Help,
  )
  try @argv_drift.compare(base, next) catch {
    @argv_drift.AuditError::Invalid(at~, ..) => assert_eq(at, "case b/argv")
  } noraise {
    _ => fail("expected changed arguments")
  }
}
