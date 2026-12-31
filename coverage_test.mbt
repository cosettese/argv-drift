///|
fn coverage_spec() -> @argv_drift.CoverageTarget {
  {
    route: ["a/b"],
    fields: ["x", "y"],
    defaults: ["y"],
    together: [["y", "x"]],
  }
}

///|
test "combination goals require one invocation and exact route segments" {
  let cases : Array[@argv_drift.Case] = ["first", "second", "other", "fail"].map(id => {
      id,
      argv: [id],
      fields: ["x", "y"],
    },
  )
  let snapshot = @argv_drift.capture(cases, (args, _) => {
    if args[0] == "fail" {
      return Rejected(code="bad", message="bad")
    }
    Parsed(route=if args[0] == "other" { ["a", "b"] } else { ["a/b"] }, bindings=[
      {
        name: "x",
        value: Flag(true),
        source: if args[0] == "second" {
          Some(Environment)
        } else {
          Some(Argv)
        },
      },
      {
        name: "y",
        value: Flag(false),
        source: if args[0] == "first" {
          Some(Default)
        } else {
          Some(Argv)
        },
      },
    ])
  })
  let spec = coverage_spec()
  let report = @argv_drift.analyze_coverage(snapshot, [spec])
  assert_eq(report.outside_routes, ["other"])
  assert_eq(report.non_parsed, ["fail"])
  assert_eq(report.goals.length(), 5)
  assert_eq(report.missing().length(), 1)
  assert_eq(report.missing()[0].kind, Combination)
  let reordered = @argv_drift.analyze_coverage(snapshot, [
    { ..spec, fields: spec.fields.rev(), together: [["x", "y"]], },
  ])
  assert_eq(report.to_json().stringify(), reordered.to_json().stringify())
}

///|
test "unknown fields and repeated combinations never inflate coverage" {
  let snapshot = @argv_drift.capture([{ id: "help", argv: [], fields: [], }], (
    _,
    _,
  ) => Help)
  let spec = coverage_spec()
  for
    invalid in [
      [],
      [spec, spec],
      [{ ..spec, defaults: ["z"], }],
      [{ ..spec, together: [["x", "x"]], }],
      [{ ..spec, together: [["x", "y"], ["y", "x"]], }],
      [{ ..spec, together: [["x", "z"]], }],
    ] {
    try @argv_drift.analyze_coverage(snapshot, invalid) catch {
      @argv_drift.AuditError::Invalid(..) => ()
    } noraise {
      _ => fail("accepted invalid targets")
    }
  }
  assert_eq(
    @argv_drift.analyze_coverage(snapshot, [spec]).missing().length(),
    5,
  )
}

///|
test "strict coverage targets support root and unvisited routes" {
  let doc = "{\"routes\":[{\"route\":[],\"fields\":[],\"defaults\":[],\"together\":[]}]}"
  let targets = @argv_drift.coverage_targets_from_json(doc)
  let snapshot = @argv_drift.capture([{ id: "root", argv: [], fields: [], }], (
    _,
    _,
  ) => Parsed(route=[], bindings=[]))
  assert_true(
    @argv_drift.analyze_coverage(snapshot, targets).missing().is_empty(),
  )
  for
    text in [
      doc.replace(old="\"fields\":", new="\"fields\":[],\"fields\":"),
      doc.replace(old="\"defaults\":[]", new="\"defaults\":null"),
      doc.replace(old="\"route\":", new="\"extra\":[],\"route\":"),
    ] {
    try @argv_drift.coverage_targets_from_json(text) catch {
      @argv_drift.AuditError::Invalid(..) => ()
    } noraise {
      _ => fail("accepted malformed coverage input")
    }
  }
}

///|
test "editing the route of one goal leaves the other goals intact" {
  let snapshot = @argv_drift.capture([{ id: "a", argv: [], fields: [], }], (
    _,
    _,
  ) => Parsed(route=["r"], bindings=[]))
  let report = @argv_drift.analyze_coverage(snapshot, [
    { route: ["r"], fields: ["x"], defaults: [], together: [], },
  ])
  report.goals[0].route.clear()
  assert_eq(report.goals[1].route, ["r"])
}
