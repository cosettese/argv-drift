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
