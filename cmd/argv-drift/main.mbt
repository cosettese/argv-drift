///|
let usage = "Usage: argv-drift [--markdown] check <baseline.json> <candidate.json>\n       argv-drift attach-identity <snapshot.json> <tool> <revision> <collector>\n       argv-drift [--markdown] check-evidence <baseline.json> <candidate.json> <tool> <baseline-revision> <candidate-revision> <collector> <cases.json> [--approval-draft | --approvals <file> --as-of YYYY-MM-DD]\n       argv-drift [--markdown] check-approved <baseline.json> <candidate.json> <approvals.json> [--as-of YYYY-MM-DD]\n       argv-drift [--markdown] check-releases <candidate.json> <release> <baseline.json> ...\n       argv-drift plan-releases <release> <baseline.json> ...\n       argv-drift [--markdown] verify-release-plan <candidate.json> <release> <baseline.json> ...\n       argv-drift plan-migrations <baseline.json> <rules.json>\n       argv-drift verify-migrations <baseline.json> <rules.json> <candidate.json>\n       argv-drift check-risk <baseline.json> <candidate.json> <review|high|critical>\n       argv-drift trace-releases <release> <snapshot.json> ...\n       argv-drift lint-migrations <baseline.json> <rules.json>\n       argv-drift check-policy <baseline.json> <candidate.json> <policy.json>\n       argv-drift plan-coverage <base.json> <pool.json> <targets.json> [--suite]\n       argv-drift check-coverage <snapshot.json> <targets.json>"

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
fn print_matrix(matrix : @drift.ReleaseMatrix, markdown : Bool) -> Unit {
  println(
    if markdown {
      matrix.to_markdown()
    } else {
      matrix.to_json().stringify(indent=2)
    },
  )
  if !matrix.compatible() {
    @env.exit(1)
  }
}

///|
async fn run_release_plan(
  releases : ArrayView[String],
  candidate : String?,
  markdown : Bool,
) -> Unit {
  try {
    let plan = @drift.plan_releases(load_baselines(releases))
    match candidate {
      None => println(plan.cases_json().stringify(indent=2))
      Some(path) => print_matrix(plan.verify(load_snapshot(path)), markdown)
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
  let raw = @env.args()
  let markdown = raw[1:] is ["--markdown", ..]
  let args = if markdown { raw[2:] } else { raw[1:] }
  if markdown &&
    !(args
    is [
      "check"
      | "check-evidence"
      | "check-approved"
      | "check-releases"
      | "verify-release-plan",
      ..,
    ]) {
    @stdio.stderr.text.write(usage + "\n")
    @env.exit(2)
  }
  match args {
    ["--help" | "-h"] => println(usage)
    ["trace-releases", .. pairs] =>
      try {
        let history = @drift.trace_releases(load_baselines(pairs))
        println(history.to_json().stringify(indent=2))
      } catch {
        error => {
          @stdio.stderr.text.write("argv-drift: \{error}\n")
          @env.exit(2)
        }
      }
    ["lint-migrations", base, rules] =>
      try {
        let warnings = load_migration_plan(load_snapshot(base), rules).warnings()
        println(Json::array(warnings.map(w => w.to_json())).stringify(indent=2))
        if !warnings.is_empty() {
          @env.exit(1)
        }
      } catch {
        error => {
          @stdio.stderr.text.write("argv-drift: \{error}\n")
          @env.exit(2)
        }
      }
    ["check-policy", base, next, path] =>
      try {
        let policy = evidence_input(path, text => {
          @drift.RiskPolicy::from_json(text)
        })
        let result = policy.evaluate(load_snapshot(base), load_snapshot(next))
        println(result.to_json().stringify(indent=2))
        if !result.passes() {
          @env.exit(1)
        }
      } catch {
        error => {
          @stdio.stderr.text.write("argv-drift: \{error}\n")
          @env.exit(2)
        }
      }
    ["plan-coverage", base, pool, targets, .. options] =>
      try {
        guard options is ([] | ["--suite"]) else {
          raise @drift.AuditError::Invalid(
            at="plan-coverage",
            reason="expected optional --suite",
          )
        }
        let plan = @drift.plan_coverage(
          load_snapshot(base),
          load_snapshot(pool),
          evidence_input(targets, text => {
            @drift.coverage_targets_from_json(text)
          }),
        )
        let output = if options.is_empty() {
          plan.to_json()
        } else {
          @drift.cases_to_json(plan.suite)
        }
        println(output.stringify(indent=2))
        if !plan.projected.missing().is_empty() {
          @env.exit(1)
        }
      } catch {
        error => {
          @stdio.stderr.text.write("argv-drift: \{error}\n")
          @env.exit(2)
        }
      }
    ["check-coverage", snapshot, targets] =>
      try {
        let report = @drift.analyze_coverage(
          load_snapshot(snapshot),
          evidence_input(targets, text => {
            @drift.coverage_targets_from_json(text)
          }),
        )
        println(report.to_json().stringify(indent=2))
        if !report.missing().is_empty() {
          @env.exit(1)
        }
      } catch {
        error => {
          @stdio.stderr.text.write("argv-drift: \{error}\n")
          @env.exit(2)
        }
      }
    ["check-risk", baseline, candidate, threshold] =>
      try {
        let threshold : @drift.RiskLevel = match threshold {
          "review" => Review
          "high" => High
          "critical" => Critical
          _ =>
            raise @drift.AuditError::Invalid(
              at="threshold",
              reason="expected review, high or critical",
            )
        }
        let risk = @drift.assess_risk(
          @drift.compare(load_snapshot(baseline), load_snapshot(candidate)),
          threshold~,
        )
        println(risk.to_json().stringify(indent=2))
        if !risk.passes() {
          @env.exit(1)
        }
      } catch {
        error => {
          @stdio.stderr.text.write("argv-drift: \{error}\n")
          @env.exit(2)
        }
      }
    ["attach-identity", snapshot, tool, revision, collector] =>
      attach_identity(snapshot, { tool, revision, collector, })
    [
      "check-evidence",
      baseline,
      candidate,
      tool,
      baseline_revision,
      candidate_revision,
      collector,
      suite,
      .. policy,
    ] =>
      check_evidence(
        {
          baseline,
          candidate,
          tool,
          baseline_revision,
          candidate_revision,
          collector,
          suite,
        },
        markdown,
        policy,
      )
    ["check-approved", baseline, candidate, approvals, .. date] =>
      try {
        let report = @drift.compare(
          load_snapshot(baseline),
          load_snapshot(candidate),
        )
        let entries = load_approvals(approvals)
        let review = match date {
          [] => @drift.apply_approvals(report, entries)
          ["--as-of", day] => @drift.apply_approvals_on(report, entries, day)
          _ =>
            raise @drift.AuditError::Invalid(
              at="check-approved",
              reason="expected --as-of YYYY-MM-DD",
            )
        }
        println(
          if markdown {
            review.to_markdown()
          } else {
            review.to_json().stringify(indent=2)
          },
        )
        if !review.passes() {
          @env.exit(1)
        }
      } catch {
        error => {
          @stdio.stderr.text.write("argv-drift: \{error}\n")
          @env.exit(2)
        }
      }
    ["plan-releases", .. releases] => run_release_plan(releases, None, markdown)
    ["verify-release-plan", candidate, .. releases] =>
      run_release_plan(releases, Some(candidate), markdown)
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
        println(
          if markdown {
            report.to_markdown()
          } else {
            report.to_json().stringify(indent=2)
          },
        )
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
        markdown,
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
