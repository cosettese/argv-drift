///|
let usage = "Usage: argv-drift check <baseline.json> <candidate.json>\n       argv-drift check-releases <candidate.json> <release> <baseline.json> ...\n       argv-drift plan-migrations <baseline.json> <rules.json>\n       argv-drift verify-migrations <baseline.json> <rules.json> <candidate.json>"

///|
async fn load_rules(
  path : String,
) -> Array[@drift.MigrationRule] raise @drift.AuditError {
  try {
    let bytes = @fs.read_binary(path)
    @drift.migration_rules_from_json(@utf8.decode(bytes[:], ignore_bom=true))
  } catch {
    error => raise @drift.AuditError::Invalid(at=path, reason="\{error}")
  }
}

///|
async fn run_migrations(
  baseline : String,
  rules : String,
  candidate : String?,
) -> Unit {
  try {
    let plan = @drift.plan_migrations(
      load_snapshot(baseline),
      load_rules(rules),
    )
    match candidate {
      None => println(plan.cases_json().stringify(indent=2))
      Some(path) => {
        let results = plan.verify(load_snapshot(path))
        println(
          Json::array(results.map(result => result.to_json())).stringify(
            indent=2,
          ),
        )
        if results.iter().any(result => !result.verified()) {
          @env.exit(1)
        }
      }
    }
  } catch {
    error => {
      @stdio.stderr.text.write("argv-drift: \{error}\n")
      @env.exit(2)
    }
  }
}

///|
async fn load_snapshot(
  path : String,
) -> @drift.Snapshot raise @drift.AuditError {
  try {
    let bytes = @fs.read_binary(path)
    let text = @utf8.decode(bytes[:], ignore_bom=true)
    @drift.Snapshot::from_json(text)
  } catch {
    error => raise @drift.AuditError::Invalid(at=path, reason="\{error}")
  }
}

///|
async fn main {
  let args = @env.args()
  match args[1:] {
    ["--help" | "-h"] => println(usage)
    ["plan-migrations", baseline, rules] =>
      run_migrations(baseline, rules, None)
    ["verify-migrations", baseline, rules, candidate] =>
      run_migrations(baseline, rules, Some(candidate))
    ["check", baseline, candidate] =>
      try {
        let report = @drift.compare(
          load_snapshot(baseline),
          load_snapshot(candidate),
        )
        println(report.to_json().stringify(indent=2))
        if !report.compatible() {
          @env.exit(1)
        }
      } catch {
        error => {
          @stdio.stderr.text.write("argv-drift: \{error}\n")
          @env.exit(2)
        }
      }
    ["check-releases", candidate, .. releases] =>
      try {
        guard !releases.is_empty() && releases.length() % 2 == 0 else {
          raise @drift.AuditError::Invalid(
            at="check-releases",
            reason="supply release and baseline file pairs",
          )
        }
        let baselines : Array[@drift.ReleaseBaseline] = []
        for pair in 0..<(releases.length() / 2) {
          let index = pair * 2
          baselines.push({
            release: releases[index],
            snapshot: load_snapshot(releases[index + 1]),
          })
        }
        let matrix = @drift.compare_releases(
          baselines,
          load_snapshot(candidate),
        )
        println(matrix.to_json().stringify(indent=2))
        if !matrix.compatible() {
          @env.exit(1)
        }
      } catch {
        error => {
          @stdio.stderr.text.write("argv-drift: \{error}\n")
          @env.exit(2)
        }
      }
    _ => {
      @stdio.stderr.text.write(usage + "\n")
      @env.exit(2)
    }
  }
}
