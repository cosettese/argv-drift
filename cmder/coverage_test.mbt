///|
test "coverage uses visible globals, positionals, explicit values and defaults" {
  let app = cli_app(false)
  let targets = @cmder.coverage_targets(app, pairwise=true)
  assert_eq(targets.length(), 1)
  assert_eq(targets[0].route, ["deploy"])
  assert_eq(targets[0].fields.length(), 6)
  assert_eq(targets[0].together.length(), 15)
  let rows : Array[@drift.Case] = [
    { id: "defaults", argv: ["deploy"], fields: targets[0].fields, },
    {
      id: "explicit",
      argv: [
        "deploy", "--region", "east", "--count", "2", "--dry-run", "-p", "prod",
        "-f", "staging", "one",
      ],
      fields: targets[0].fields,
    },
  ]
  let report = @drift.analyze_coverage(@cmder.capture(app, rows), targets)
  assert_eq(report.goals.length(), 24)
  assert_true(report.missing().is_empty(), msg=report.to_json().stringify())
}
