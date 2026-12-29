///|
/// Render the documented snapshot format without merging token boundaries.
fn describe(outcome : Json) -> String raise {
  match outcome {
    { "outcome": "parsed", "route": route, "bindings": Array(bindings), .. } => {
      let parts = []
      for binding in bindings {
        guard binding
          is {
            "name": String(name),
            "kind": String(kind),
            "value": value,
            "source": source,
            ..
          } else {
          fail("missing binding data")
        }
        let origin = match source {
          String(label) => " (" + label + ")"
          Null => ""
          _ => fail("invalid binding source")
        }
        let rendered = if kind == "undeclared" {
          "undeclared"
        } else {
          value.stringify()
        }
        parts.push(Json::string(name).stringify() + "=" + rendered + origin)
      }
      route.stringify() + " " + parts.join(", ")
    }
    { "outcome": "rejected", "code": code, .. } =>
      "rejected " + code.stringify()
    { "outcome": "help", .. } => "help"
    { "outcome": "version", .. } => "version"
    _ => fail("unknown snapshot outcome")
  }
}

///|
fn summaries(snapshot : @drift.Snapshot) -> Map[String, String] raise {
  guard snapshot.to_json() is { "cases": Array(rows), .. } else {
    fail("missing snapshot cases")
  }
  let result : Map[String, String] = Map([])
  for row in rows {
    guard row is { "id": String(id), "observation": outcome, .. } else {
      fail("incomplete snapshot row")
    }
    result[id] = describe(outcome)
  }
  result
}

///|
fn overview(cases : Array[@drift.Case], profile : String) -> String raise {
  let base = @capture.capture(migration_cli("baseline"), cases)
  let next = @capture.capture(migration_cli(profile), cases)
  let risk = @drift.assess_risk(@drift.compare(base, next))
  let before = summaries(base)
  let after = summaries(next)
  let levels : Map[String, Int32] = Map([])
  for item in risk.items {
    let id = item.finding.case_id
    let level = match item.level {
      Review => 1
      High => 2
      Critical => 3
    }
    levels[id] = Int32::max(level, levels.get(id).unwrap_or(0))
  }
  let labels = ["OK", "REVIEW", "HIGH", "CRITICAL"]
  let lines = ["baseline -> " + profile]
  for input in cases {
    let label = labels[levels.get(input.id).unwrap_or(0)]
    let tokens = input.argv
      .map(token => Json::string(token).stringify())
      .join(" ")
    lines.push(
      "[" + label + "] " + tokens + "  " + Json::string(input.id).stringify(),
    )
    lines.push("  before  " + before[input.id])
    lines.push("  after   " + after[input.id])
  }
  lines.push(
    "Checked \{cases.length()} calls, \{levels.length()} changed, \{risk.items.length()} findings.",
  )
  lines.join("\n")
}
