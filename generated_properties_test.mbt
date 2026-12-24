///|
test "all binary five-release histories match a case-level state machine" {
  let cases : Array[@argv_drift.Case] = [
    { id: "ship", argv: ["ship"], fields: [], },
  ]
  let home = @argv_drift.capture(cases, (_, _) => {
    Parsed(route=["ship"], bindings=[])
  })
  let away = @argv_drift.capture(cases, (_, _) => {
    Rejected(code="missing", message="missing")
  })
  for mask in 0..<32 {
    let series : Array[@argv_drift.ReleaseBaseline] = Array::makei(5, i => {
      release: "r" + i.to_string(),
      snapshot: if (mask & (1 << i)) == 0 {
        home
      } else {
        away
      },
    })
    let history = @argv_drift.trace_releases(series)
    let mut seen = false
    let mut prior = false
    for index, step in history.steps {
      let changed = ((mask >> (index + 1)) & 1) != (mask & 1)
      assert_eq(!step.active.is_empty(), changed)
      assert_eq(!step.introduced.is_empty(), changed && !seen)
      assert_eq(!step.restored.is_empty(), prior && !changed)
      assert_eq(!step.recurring.is_empty(), seen && changed && !prior)
      assert_eq(step.changes.compatible(), changed == prior)
      prior = changed
      seen = seen || changed
    }
  }
}

///|
test "generated argv pairs preserve token boundaries across snapshots and plans" {
  let tokens = [
    "", "--", "a b", "a", "b", "資料", "\n", "\"", "\\", "-2147483648",
  ]
  for left in tokens {
    for right in tokens {
      let cases : Array[@argv_drift.Case] = [
        { id: "split", argv: [left, right], fields: ["args"], },
        { id: "joined", argv: [left + " " + right], fields: ["args"], },
      ]
      let round = @argv_drift.cases_from_json(
        @argv_drift.cases_to_json(cases).stringify(),
      )
      assert_eq(round.filter(c => c.id == "split")[0].argv, [left, right])
      let snapshot = @argv_drift.capture(round, (args, _) => {
        Parsed(route=[], bindings=[
          {
            name: "args",
            value: Positionals(args.to_owned()),
            source: Some(Argv),
          },
        ])
      })
      let text = snapshot.to_json().stringify()
      let restored = @argv_drift.Snapshot::from_json(text)
      assert_eq(restored.to_json().stringify(), text)
      assert_true(@argv_drift.compare(snapshot, restored).compatible())
      let plan = @argv_drift.plan_migration_spans(restored, [
        {
          case_id: "split",
          spans: [
            {
              index: 0,
              expected: [left, right],
              replacement: [left + " " + right],
            },
          ],
        },
      ])
      assert_true(
        plan
        .warnings()
        .iter()
        .any(w => w.hazard == MergedInputs && w.related == ["joined"]),
      )
      assert_eq(snapshot.to_json().stringify(), text)
    }
  }
}
