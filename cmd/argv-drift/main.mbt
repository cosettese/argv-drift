///|
let usage = "Usage: argv-drift check <baseline.json> <candidate.json>\n       argv-drift check-approved <baseline.json> <candidate.json> <approvals.json>\n       argv-drift check-releases <candidate.json> <release> <baseline.json> ...\n       argv-drift plan-releases <release> <baseline.json> ...\n       argv-drift verify-release-plan <candidate.json> <release> <baseline.json> ...\n       argv-drift plan-migrations <baseline.json> <rules.json>\n       argv-drift verify-migrations <baseline.json> <rules.json> <candidate.json>"

///|
async fn load_approvals(
  path : String,
) -> Array[@drift.Approval] raise @drift.AuditError {
  try {
    let bytes = @fs.read_binary(path)
    @drift.approvals_from_json(@utf8.decode(bytes[:], ignore_bom=true))
  } catch {
    error => raise @drift.AuditError::Invalid(at=path, reason="\{error}")
  }
}

///|
async fn load_baselines(
  releases : ArrayView[String],
) -> Array[@drift.ReleaseBaseline] {
  guard !releases.is_empty() && releases.length() % 2 == 0 else {
    raise @drift.AuditError::Invalid(
      at="releases",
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
  baselines
}

///|
fn print_matrix(matrix : @drift.ReleaseMatrix) -> Unit {
  println(matrix.to_json().stringify(indent=2))
  if !matrix.compatible() {
    @env.exit(1)
  }
}

///|
async fn run_release_plan(
  releases : ArrayView[String],
  candidate : String?,
) -> Unit {
  try {
    let plan = @drift.plan_releases(load_baselines(releases))
    match candidate {
      None => println(plan.cases_json().stringify(indent=2))
      Some(path) => print_matrix(plan.verify(load_snapshot(path)))
    }
  } catch {
    error => {
      @stdio.stderr.text.write("argv-drift: \{error}\n")
      @env.exit(2)
    }
  }
}

///|
async fn load_migration_plan(
  baseline : @drift.Snapshot,
  path : String,
) -> @drift.MigrationPlan raise @drift.AuditError {
  try {
    let bytes = @fs.read_binary(path)
    @drift.plan_migrations_from_json(
      baseline,
      @utf8.decode(bytes[:], ignore_bom=true),
    )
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
    let plan = load_migration_plan(load_snapshot(baseline), rules)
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
    ["check-approved", baseline, candidate, approvals] =>
      try {
        let report = @drift.compare(
          load_snapshot(baseline),
          load_snapshot(candidate),
        )
        let review = @drift.apply_approvals(report, load_approvals(approvals))
        println(review.to_json().stringify(indent=2))
        if !review.passes() {
          @env.exit(1)
        }
      } catch {
        error => {
          @stdio.stderr.text.write("argv-drift: \{error}\n")
          @env.exit(2)
        }
      }
    ["plan-releases", .. releases] => run_release_plan(releases, None)
    ["verify-release-plan", candidate, .. releases] =>
      run_release_plan(releases, Some(candidate))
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
      print_matrix(
        @drift.compare_releases(
          load_baselines(releases),
          load_snapshot(candidate),
        ),
      ) catch {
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
