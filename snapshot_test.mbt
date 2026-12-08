///|
fn demo_case(id : String, argv : Array[String]) -> @argv_drift.Case {
  { id, argv, fields: ["count", "paths", "optional", "quiet", "removed"], }
}

///|
fn demo_observation(
  argv : ArrayView[String],
  _ : ArrayView[String],
) -> @argv_drift.Observation raise {
  let count = match argv[0:] {
    ["min", ..] => -2147483648
    ["max", ..] => 2147483647
    _ => fail("expected min or max")
  }
  Parsed(route=["copy"], bindings=[
    {
      name: "paths",
      value: Positionals(["", "带 空格.txt", "-literal"]),
      source: Some(Argv),
    },
    { name: "optional", value: Text(None), source: None, },
    { name: "count", value: Integer(Some(count)), source: Some(Argv), },
    { name: "quiet", value: Flag(false), source: None, },
    { name: "removed", value: Undeclared, source: None, },
  ])
}

///|
test "snapshot round trips Int32 limits and literal Unicode argv" {
  let cases = [
    demo_case("min", ["min", "带 空格"]),
    demo_case("max", ["max"]),
  ]
  let captured = @argv_drift.capture(cases, demo_observation)
  let encoded = captured.to_json().stringify()
  let decoded = @argv_drift.Snapshot::from_json(encoded)
  assert_eq(decoded.to_json().stringify(), encoded)
  assert_true(@argv_drift.compare(captured, decoded).compatible())
  assert_true(encoded.contains("-2147483648"))
  assert_true(encoded.contains("2147483647"))
  assert_true(encoded.contains("带 空格"))
}

///|
test "snapshot and report order are stable under case and field permutations" {
  let low = demo_case("one", ["min"])
  let high = demo_case("two", ["max"])
  let a = @argv_drift.capture([low, high], demo_observation)
  let b = @argv_drift.capture(
    [{ ..high, fields: high.fields.rev(), }, low],
    demo_observation,
  )
  assert_eq(a.to_json().stringify(), b.to_json().stringify())
  let new_a = @argv_drift.capture([low, high], (_, _) => Help)
  let new_b = @argv_drift.capture([high, low], (_, _) => Help)
  assert_eq(
    @argv_drift.compare(a, new_a).to_json().stringify(),
    @argv_drift.compare(b, new_b).to_json().stringify(),
  )
}

///|
test "invalid snapshot data is refused and a subsequent valid read succeeds" {
  let encoded = @argv_drift.capture(
      [demo_case("max", ["max"])],
      demo_observation,
    )
    .to_json()
    .stringify()
  for value in ["2147483648", "-2147483649", "2147483647.00000001", "1e0"] {
    let invalid = encoded.replace(old="2147483647", new=value)
    let reason = try @argv_drift.Snapshot::from_json(invalid) catch {
      error => "\{error}"
    } noraise {
      _ => fail("invalid numeric representation accepted: " + value)
    }
    assert_true(reason.contains("Int32"))
  }
  for
    invalid in [
      "{",
      encoded.replace(old="snapshot-v1", new="snapshot-v2"),
      encoded.replace(old="\"cases\":", new="\"extra\":0,\"cases\":"),
      encoded.replace(old="\"cases\":", new="\"cases\":[],\"cases\":"),
      encoded.replace(
        old="\"kind\":\"integer\"",
        new="\"kind\":\"unrecognized\"",
      ),
      encoded.replace(old="\"source\":\"argv\"", new="\"source\":null"),
    ] {
    try @argv_drift.Snapshot::from_json(invalid) catch {
      @argv_drift.AuditError::Invalid(..) => ()
    } noraise {
      _ => fail("invalid snapshot was accepted")
    }
  }
  assert_eq(
    @argv_drift.Snapshot::from_json(encoded).to_json().stringify(),
    encoded,
  )
}

///|
test "case suite rejects duplicate IDs, duplicate fields and NUL argv" {
  for
    text in [
      "{\"cases\":[]}", "{\"cases\":[{\"id\":\"x\",\"argv\":[],\"fields\":[]},{\"id\":\"x\",\"argv\":[],\"fields\":[]}]}",
      "{\"cases\":[{\"id\":\"x\",\"argv\":[],\"fields\":[\"a\",\"a\"]}]}", "{\"cases\":[{\"id\":\"x\",\"argv\":[\"a\\u0000b\"],\"fields\":[]}]}",
    ] {
    try @argv_drift.cases_from_json(text) catch {
      @argv_drift.AuditError::Invalid(..) => ()
    } noraise {
      _ => fail("invalid suite was accepted")
    }
  }
}

///|
test "comparison rejects missing, additional or edited cases" {
  let first = demo_case("a", ["min"])
  let second = demo_case("b", ["max"])
  let baseline = @argv_drift.capture([first, second], demo_observation)
  let changed_suites = [
    [first],
    [first, second, demo_case("c", ["min"])],
    [{ ..first, argv: ["max"], }, second],
  ]
  for suite in changed_suites {
    let candidate = @argv_drift.capture(suite, demo_observation)
    try @argv_drift.compare(baseline, candidate) catch {
      @argv_drift.AuditError::Invalid(..) => ()
    } noraise {
      _ => fail("different case suite was compared")
    }
  }
  let candidate = @argv_drift.capture([{ ..first, fields: [], }, second], (
    argv,
    fields,
  ) => if fields.is_empty() { Help } else { demo_observation(argv, fields) })
  try @argv_drift.compare(baseline, candidate) catch {
    @argv_drift.AuditError::Invalid(at~, ..) =>
      assert_true(at.contains("/fields"))
  } noraise {
    _ => fail("changed observation coverage was compared")
  }
}

///|
test "capture rejects missing bindings and snapshots own their inputs" {
  let args = ["max"]
  let input = demo_case("sample", args)
  let snapshot = @argv_drift.capture([input], demo_observation)
  let encoded = snapshot.to_json().stringify()
  args[0] = "min"
  input.fields[0] = "ignored"
  assert_eq(snapshot.to_json().stringify(), encoded)
  try
    @argv_drift.capture([demo_case("broken", ["min"])], (_, _) => {
      Parsed(route=[], bindings=[])
    })
  catch {
    @argv_drift.AuditError::Invalid(..) => ()
    error => fail("unexpected error: \{error}")
  } noraise {
    _ => fail("capture accepted partial observations")
  }
}

///|
test "comparison detects route and source changes and keeps rejection wording neutral" {
  let input : @argv_drift.Case = { id: "copy", argv: [], fields: ["steps"], }
  let before = @argv_drift.capture([input], (_, _) => {
    Parsed(route=["old"], bindings=[
      { name: "steps", value: Integer(Some(1)), source: Some(Default), },
    ])
  })
  let after = @argv_drift.capture([input], (_, _) => {
    Parsed(route=["new"], bindings=[
      { name: "steps", value: Integer(Some(1)), source: Some(Argv), },
    ])
  })
  let report = @argv_drift.compare(before, after)
  assert_eq(report.findings.map(finding => finding.kind), [
    RouteChanged,
    BindingChanged,
  ])
  let reject_before = @argv_drift.capture([input], (_, _) => {
    Rejected(code="parse_error", message="old help")
  })
  let reject_after = @argv_drift.capture([input], (_, _) => {
    Rejected(code="parse_error", message="new help")
  })
  let different = @argv_drift.capture([input], (_, _) => {
    Rejected(code="missing_option", message="requires input")
  })
  assert_true(@argv_drift.compare(reject_before, reject_after).compatible())
  assert_eq(
    @argv_drift.compare(reject_before, different).findings[0].kind,
    RejectionChanged,
  )
}
