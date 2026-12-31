///|
fn risk_binding(
  name : String,
  value : Int32?,
  source : @argv_drift.Source?,
) -> @argv_drift.Binding {
  { name, value: Integer(value), source, }
}

///|
test "paired losses and gains are critical only within the same invocation" {
  let cases : Array[@argv_drift.Case] = [
    { id: "both", argv: ["both"], fields: ["a", "b"], },
    { id: "loss", argv: ["loss"], fields: ["a", "b"], },
    { id: "gain", argv: ["gain"], fields: ["a", "b"], },
  ]
  let empty_a = risk_binding("a", None, None)
  let empty_b = risk_binding("b", None, None)
  let base = @argv_drift.capture(cases, (args, _) => {
    Parsed(route=[], bindings=[
      if args[0] == "gain" {
        empty_a
      } else {
        risk_binding("a", Some(5), Some(Argv))
      },
      empty_b,
    ])
  })
  let next = @argv_drift.capture(cases, (args, _) => {
    Parsed(route=[], bindings=[
      empty_a,
      if args[0] == "loss" {
        empty_b
      } else {
        risk_binding("b", Some(5), Some(Argv))
      },
    ])
  })
  let report = @argv_drift.compare(base, next)
  let risk = @argv_drift.assess_risk(report, threshold=Critical)
  assert_false(risk.passes())
  assert_eq(risk.items.length(), 4)
  for item in risk.items {
    assert_eq(item.reason == PossibleRebinding, item.finding.case_id == "both")
    assert_eq(item.level == Critical, item.finding.case_id == "both")
  }
  assert_eq(
    risk.to_json().stringify(),
    @argv_drift.assess_risk(report, threshold=Critical).to_json().stringify(),
  )
}

///|
test "source-only drift stays visible below the blocking threshold" {
  let cases : Array[@argv_drift.Case] = [
    { id: "run", argv: [], fields: ["steps"], },
  ]
  let base = @argv_drift.capture(cases, (_, _) => {
    Parsed(route=[], bindings=[risk_binding("steps", Some(1), Some(Default))])
  })
  let next = @argv_drift.capture(cases, (_, _) => {
    Parsed(route=[], bindings=[
      risk_binding("steps", Some(1), Some(Environment)),
    ])
  })
  let report = @argv_drift.compare(base, next)
  assert_false(@argv_drift.assess_risk(report).passes())
  let risk = @argv_drift.assess_risk(report, threshold=High)
  assert_true(risk.passes())
  assert_eq(risk.items[0].reason, SourceChange)
  assert_true(@argv_drift.assess_risk(@argv_drift.compare(base, base)).passes())
}

///|
test "classify route, outcome, type and default transitions independently" {
  let cases : Array[@argv_drift.Case] = [
    { id: "run", argv: [], fields: ["steps"], },
  ]
  let original = risk_binding("steps", Some(1), Some(Default))
  let base = @argv_drift.capture(cases, (_, _) => {
    Parsed(route=["up"], bindings=[original])
  })
  let pairs : Array[(@argv_drift.Observation, @argv_drift.RiskReason)] = [
    (Parsed(route=["down"], bindings=[original]), RouteRedirect),
    (
      Parsed(route=["up"], bindings=[{ ..original, value: Integer(Some(2)), }]),
      DefaultChange,
    ),
    (
      Parsed(route=["up"], bindings=[{ ..original, value: Text(Some("1")), }]),
      TypeChange,
    ),
    (Rejected(code="bad", message="invalid"), CommandRejected),
    (Help, OutcomeTransition),
  ]
  for (observation, reason) in pairs {
    let next = @argv_drift.capture(cases, (_, _) => observation)
    let risk = @argv_drift.assess_risk(
      @argv_drift.compare(base, next),
      threshold=High,
    )
    assert_false(risk.passes())
    assert_eq(risk.items[0].reason, reason)
  }
}

///|
test "values that move between explicit fields are critical" {
  fn change(
    before : Array[(String, @argv_drift.BindingValue)],
    after : Array[(String, @argv_drift.BindingValue)],
  ) -> Array[@argv_drift.RiskLevel] raise {
    let input : @argv_drift.Case = {
      id: "copy",
      argv: ["copy"],
      fields: before.map(item => item.0),
    }
    fn observe(
      values : Array[(String, @argv_drift.BindingValue)],
    ) -> @argv_drift.Snapshot raise {
      @argv_drift.capture([input], (_, _) => {
        Parsed(
          route=["copy"],
          bindings=values.map(item => {
            name: item.0,
            value: item.1,
            source: Some(Argv),
          }),
        )
      })
    }
    @argv_drift.assess_risk(
      @argv_drift.compare(observe(before), observe(after)),
    ).items.map(item => item.level)
  }

  assert_true(
    change([("dst", Text(Some("b"))), ("src", Text(Some("a")))], [
      ("dst", Text(Some("a"))),
      ("src", Text(Some("b"))),
    ]) ==
    [Critical, Critical],
  )
  // A first operand pushed into a variadic field is also a reassignment.
  assert_true(
    change([("rest", Positionals(["b", "c"])), ("src", Positionals(["a"]))], [
      ("rest", Positionals(["a", "c"])),
      ("src", Positionals(["b"])),
    ]) ==
    [Critical, Critical],
  )
  // Independent edits and flags that merely share a Boolean stay high.
  assert_true(
    change([("a", Integer(Some(1))), ("b", Integer(Some(2)))], [
      ("a", Integer(Some(3))),
      ("b", Integer(Some(4))),
    ]) ==
    [High, High],
  )
  assert_true(
    change([("a", Flag(true)), ("b", Flag(false))], [
      ("a", Flag(false)),
      ("b", Flag(true)),
    ]) ==
    [High, High],
  )
}
