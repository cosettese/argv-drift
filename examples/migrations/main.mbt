///|
fn migration_cli(profile : String) -> @cli.CliApp raise @cli.CliError {
  let regress = profile == "regressed"
  let up_options = if regress {
    [@cli.int("steps"), @cli.int("max-attempts", short='s')]
  } else {
    [
      @cli.bool("dry-run"),
      @cli.int("steps", short='s'),
      @cli.int("max-attempts"),
    ]
  }
  @cli.cli(name="myapp", commands=[
    @cli.command(name="db", subcommands=[
      @cli.command(name="migrate", subcommands=[
        @cli.command(
          name="up",
          description=if profile == "compatible" {
            "Apply migrations"
          } else {
            "Apply pending migrations"
          },
          options=up_options,
          run=_ => fail("capture must never execute a migration"),
        ),
        @cli.command(
          name="down",
          options=[
            @cli.int("steps", short='s', default=if regress { 2 } else { 1 }),
          ],
          run=_ => fail("capture must never execute a migration"),
        ),
      ]),
    ]),
  ])
}

///|
async fn main {
  let argv = @env.args()
  match argv[1:] {
    ["overview", "compatible" | "regressed" as profile, path] =>
      try {
        let cases = @drift.cases_from_json(
          @utf8.decode(@fs.read_binary(path)[:], ignore_bom=true),
        )
        println(overview(cases, profile))
      } catch {
        error => {
          @stdio.stderr.text.write("migration demo: \{error}\n")
          @env.exit(2)
        }
      }
    ["minimize", path, id] =>
      try {
        let cases = @drift.cases_from_json(
          @utf8.decode(@fs.read_binary(path)[:], ignore_bom=true),
        )
        let old = migration_cli("baseline")
        let new = migration_cli("regressed")
        guard cases.filter(c => c.id == id) is [input] else {
          fail("unknown case id: " + id)
        }
        let changes = @drift.compare(
          @capture.capture(old, [input]),
          @capture.capture(new, [input]),
        )
        guard changes.findings.filter(f => f.kind == OutcomeChanged) is [target] else {
          fail("select a case with an outcome change")
        }
        let result = @capture.minimize_regression(old, new, input, target)
        println(result.to_json().stringify(indent=2))
      } catch {
        error => {
          @stdio.stderr.text.write("migration demo: \{error}\n")
          @env.exit(2)
        }
      }
    ["spellings", "compatible" | "regressed" as profile] =>
      try {
        let audit = @capture.audit_spellings(
          migration_cli("baseline"),
          migration_cli(profile),
        )
        println(audit.to_json().stringify(indent=2))
        if !audit.passes() {
          @env.exit(1)
        }
      } catch {
        error => {
          @stdio.stderr.text.write("migration demo: \{error}\n")
          @env.exit(2)
        }
      }
    ["boundaries"] =>
      try {
        let cases = @capture.boundary_cases(migration_cli("baseline"))
        println(@drift.cases_to_json(cases).stringify(indent=2))
      } catch {
        error => {
          @stdio.stderr.text.write("migration demo: \{error}\n")
          @env.exit(2)
        }
      }
    ["suggest", baseline_path, rules_path] =>
      try {
        let baseline = @drift.Snapshot::from_json(
          @utf8.decode(@fs.read_binary(baseline_path)[:], ignore_bom=true),
        )
        let rules = @drift.migration_rules_from_json(
          @utf8.decode(@fs.read_binary(rules_path)[:], ignore_bom=true),
        )
        let suggestions = @capture.audit_migrations(
          migration_cli("regressed"),
          baseline,
          rules,
        )
        println(
          Json::array(suggestions.map(result => result.to_json())).stringify(
            indent=2,
          ),
        )
        if suggestions.iter().any(result => !result.verified()) {
          @env.exit(1)
        }
      } catch {
        error => {
          @stdio.stderr.text.write("migration demo: \{error}\n")
          @env.exit(2)
        }
      }
    ["baseline" | "compatible" | "regressed" | "stable" as profile, path] =>
      try {
        let bytes = @fs.read_binary(path)
        let text = @utf8.decode(bytes[:], ignore_bom=true)
        let app = migration_cli(profile)
        let cases = @drift.cases_from_json(text)
        let snapshot = if profile == "stable" {
          @capture.capture_stable(app, cases)
        } else {
          @capture.capture(app, cases)
        }
        println(snapshot.to_json().stringify(indent=2))
      } catch {
        error => {
          @stdio.stderr.text.write("migration demo: \{error}\n")
          @env.exit(2)
        }
      }
    _ => {
      @stdio.stderr.text.write(
        "Usage: <baseline|compatible|regressed|stable> <cases.json>\n       overview <compatible|regressed> <cases.json>\n       boundaries\n       spellings <compatible|regressed>\n       minimize <cases.json> <case-id>\n       suggest <baseline.json> <rules.json>\n",
      )
      @env.exit(2)
    }
  }
}
