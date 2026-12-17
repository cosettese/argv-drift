///|
priv struct EvidenceInputs {
  baseline : String
  candidate : String
  tool : String
  baseline_revision : String
  candidate_revision : String
  collector : String
  suite : String
}

///|
async fn[T] evidence_input(
  path : String,
  decode : (StringView) -> T raise,
) -> T raise @drift.AuditError {
  try {
    let bytes = @fs.read_binary(path)
    decode(@utf8.decode(bytes[:], ignore_bom=true))
  } catch {
    error => raise @drift.AuditError::Invalid(at=path, reason="\{error}")
  }
}

///|
async fn attach_identity(
  path : String,
  identity : @drift.CaptureIdentity,
) -> Unit {
  println(
    @drift.Evidence::attach(load_snapshot(path), identity)
    .to_json()
    .stringify(indent=2),
  ) catch {
    error => {
      @stdio.stderr.text.write("argv-drift: \{error}\n")
      @env.exit(2)
    }
  }
}

///|
async fn check_evidence(input : EvidenceInputs, markdown : Bool) -> Unit {
  try {
    let baseline = evidence_input(input.baseline, text => {
      @drift.Evidence::from_json(text)
    })
    let candidate = evidence_input(input.candidate, text => {
      @drift.Evidence::from_json(text)
    })
    let suite = evidence_input(input.suite, text => {
      @drift.suite_sha256(@drift.cases_from_json(text))
    })
    let review = @drift.verify_evidence(baseline, candidate, {
      tool: input.tool,
      baseline_revision: input.baseline_revision,
      candidate_revision: input.candidate_revision,
      collector: input.collector,
      suite_sha256: suite,
    })
    println(
      if markdown {
        review.to_markdown()
      } else {
        review.to_json().stringify(indent=2)
      },
    )
    if !review.report.compatible() {
      @env.exit(1)
    }
  } catch {
    error => {
      @stdio.stderr.text.write("argv-drift: \{error}\n")
      @env.exit(2)
    }
  }
}
