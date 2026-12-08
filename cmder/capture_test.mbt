///|
fn cli_app(change : Bool) -> @cli.CliApp raise @cli.CliError {
  @cli.cli(
    name="ship",
    options=[@cli.string("region", default="north", global=true)],
    commands=[
      @cli.command(
        name="deploy",
        options=[
          @cli.string("project", short=if change { 'j' } else { 'p' }),
          @cli.string("profile", short=if change { 'p' } else { 'f' }),
          @cli.bool("dry-run"),
          @cli.int("count", default=1),
        ],
        positionals=[@cli.positional("paths", multiple=true)],
        run=_ => fail("capture executed a command handler"),
      ),
    ],
  )
}

///|
test "short option rebind is detected even when both real parses succeed" {
  let cases : Array[@drift.Case] = [
    {
      id: "deploy",
      argv: ["deploy", "-p", "prod", "--dry-run", "a b", "--", "--literal"],
      fields: ["project", "profile", "region", "count", "paths", "dry-run"],
    },
  ]
  let previous = @cmder.capture(cli_app(false), cases)
  let current = @cmder.capture(cli_app(true), cases)
  let report = @drift.compare(previous, current)
  assert_eq(report.checked_cases, 1)
  assert_eq(report.findings.map(finding => finding.field), [
    Some("profile"),
    Some("project"),
  ])
  assert_true(
    report.findings.iter().all(finding => finding.kind == BindingChanged),
  )
  let snapshot = previous.to_json().stringify()
  assert_true(snapshot.contains("a b"))
  assert_true(snapshot.contains("--literal"))
  assert_true(snapshot.contains("north"))
  assert_true(snapshot.contains("default"))
}

///|
test "cmder reports parser rejection and a later valid call still succeeds" {
  let app = cli_app(false)
  let cases : Array[@drift.Case] = [
    {
      id: "overflow",
      argv: ["deploy", "--count", "2147483648"],
      fields: ["count"],
    },
    {
      id: "valid",
      argv: ["deploy", "--count", "-2147483648"],
      fields: ["count"],
    },
    { id: "help", argv: ["deploy", "--help"], fields: [], },
  ]
  let snapshot = @cmder.capture(app, cases)
  let text = snapshot.to_json().stringify()
  assert_true(text.contains("integer_out_of_range"))
  assert_true(text.contains("-2147483648"))
  assert_true(text.contains("\"outcome\":\"help\""))
  assert_true(
    @drift.compare(snapshot, @drift.Snapshot::from_json(text)).compatible(),
  )
}
