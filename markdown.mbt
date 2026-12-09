///|
fn write_review_json(out : StringBuilder, value : Json) -> Unit {
  // User-provided text stays inside JSON strings. In particular, literal
  // newlines cannot put a fence or Markdown heading on its own line.
  out.write_string("````json\n")
  out.write_string(value.stringify(indent=2))
  out.write_string("\n````\n\n")
}

///|
fn write_review_findings(
  out : StringBuilder,
  findings : Array[Finding],
  heading : String,
) -> Unit {
  let groups : Map[String, Array[Finding]] = Map([])
  let case_ids = []
  for finding in findings {
    let id = finding.case_id
    if !groups.contains(id) {
      case_ids.push(id)
      groups[id] = []
    }
    groups[id].push(finding)
  }
  for index, case_id in case_ids {
    let changes = groups[case_id]
    out.write_string("\{heading} Case \{index + 1}\n\n")
    write_review_json(out, {
      "case_id": Json::string(case_id),
      "argv": @json.to_json(changes[0].argv),
    })
    for finding in changes {
      let label = match finding.kind {
        OutcomeChanged => "Parser outcome changed"
        RejectionChanged => "Rejection reason changed"
        RouteChanged => "Command route changed"
        BindingChanged => "Binding changed"
      }
      out.write_string("**\{label}**\n\n")
      write_review_json(out, {
        "field": finding.field.map(Json::string).unwrap_or(Json::null()),
        "before": finding.before,
        "after": finding.after,
      })
    }
  }
}

///|
fn write_comparison(
  out : StringBuilder,
  report : Report,
  heading : String,
) -> Unit {
  let verdict = if report.compatible() {
    "Compatible"
  } else {
    "Changes detected"
  }
  out.write_string("**\{verdict}**\n\n")
  out.write_string("Cases checked: \{report.checked_cases}  \n")
  out.write_string("Findings: \{report.findings.length()}\n\n")
  write_review_findings(out, report.findings, heading)
}

///|
/// Render a comparison grouped by downstream invocation.
pub fn Report::to_markdown(self : Report) -> String {
  let out = StringBuilder()
  out.write_string("# CLI compatibility\n\n")
  write_comparison(out, self, "##")
  out.to_string()
}

///|
/// Render independent verdicts and evidence for each supported release.
pub fn ReleaseMatrix::to_markdown(self : ReleaseMatrix) -> String {
  let out = StringBuilder()
  let verdict = if self.compatible() {
    "Compatible"
  } else {
    "Changes detected"
  }
  out.write_string("# Supported releases\n\n")
  out.write_string("**\{verdict}**\n\n")
  for index, entry in self.reviews {
    out.write_string("## Release \{index + 1}\n\n")
    write_review_json(out, { "release": Json::string(entry.release) })
    write_comparison(out, entry.report, "###")
  }
  out.to_string()
}

///|
/// Put blocking findings first and retain approved evidence and reasons.
pub fn ApprovalReview::to_markdown(self : ApprovalReview) -> String {
  let out = StringBuilder()
  out.write_string("# CLI change review\n\n")
  let verdict = if self.passes() { "Pass" } else { "Blocked" }
  out.write_string("**\{verdict}**\n\n")
  out.write_string("Cases checked: \{self.checked_cases}  \n")
  out.write_string("Unapproved findings: \{self.unapproved.length()}  \n")
  out.write_string("Accepted findings: \{self.accepted.length()}\n\n")
  if !self.unapproved.is_empty() {
    out.write_string("## Unapproved changes\n\n")
    write_review_findings(out, self.unapproved, "###")
  }
  if !self.accepted.is_empty() {
    out.write_string("## Accepted changes\n\n")
    for approval in self.accepted {
      write_review_json(out, approval.to_json())
    }
  }
  out.to_string()
}
