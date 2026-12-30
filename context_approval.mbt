///|
fn EvidenceReview::case_contexts(self : EvidenceReview) -> Map[String, Json] {
  let contexts : Map[String, Json] = Map([])
  // Verified snapshots have the same IDs and canonical ordering.
  for index, old in self.original.rows {
    let next = self.proposed.rows[index]
    contexts[old.input.id] = {
      "argv": @json.to_json(old.input.argv),
      "fields": @json.to_json(old.input.fields),
      "before": observation_json(old.observation),
      "after": observation_json(next.observation),
    }
  }
  contexts
}

///|
/// Write a reviewable document. Empty reasons deliberately fail validation.
/// Each entry owns its context, even when findings share an invocation.
pub fn EvidenceReview::approval_draft(
  self : EvidenceReview,
) -> Json raise AuditError {
  let contexts = self.case_contexts()
  let report = compare(self.original, self.proposed)
  let approvals : Array[Json] = report.findings.map(finding => {
    "reason": Json::string(""),
    "finding": finding.to_json(),
    "context": copy_evidence(contexts[finding.case_id]),
  })
  {
    "format": Json::string("argv-drift/context-approvals-v1"),
    "baseline": identity_json(self.baseline),
    "suite_sha256": Json::string(self.suite_sha256),
    "approvals": Json::array(approvals),
  }
}

///|
fn require_context(
  expected : Json,
  actual : Json,
  path : String,
) -> Unit raise AuditError {
  guard same_evidence(expected, actual) else {
    raise invalid(
      path, "approval context changed; review the current evidence and create a fresh draft",
    )
  }
}

///|
/// Reuse a decision across candidate builds only while the complete case,
/// baseline identity and suite still match. Legacy approvals lack this context.
pub fn EvidenceReview::check_approvals(
  self : EvidenceReview,
  document : StringView,
  as_of~ : String,
) -> ApprovalReview raise AuditError {
  let doc = as_object(read_json(document), "$")
  guard doc.get("format") is Some(String("argv-drift/context-approvals-v1")) else {
    raise invalid(
      "$/format", "expected contextual approvals; regenerate with --approval-draft and review each change",
    )
  }
  verify_keys(doc, ["format", "baseline", "suite_sha256", "approvals"], "$")
  require_context(identity_json(self.baseline), doc["baseline"], "$/baseline")
  require_context(
    Json::string(self.suite_sha256),
    doc["suite_sha256"],
    "$/suite_sha256",
  )
  let current = self.case_contexts()
  let entries : Array[Json] = []
  for index, item in as_array(doc["approvals"], "$/approvals") {
    let path = "$/approvals/\{index}"
    let entry = as_object(item, path)
    let context = required(entry, "context", path)
    let finding = as_object(required(entry, "finding", path), path + "/finding")
    let id = as_text(
      required(finding, "case_id", path + "/finding"),
      path + "/finding/case_id",
    )
    guard current.get(id) is Some(expected) else {
      raise invalid(
        path + "/finding/case_id",
        "unknown case; review the current suite",
      )
    }
    require_context(expected, context, path + "/context")
    // Keep all remaining keys for the strict reason, expiry and finding reader.
    entry.remove("context")
    entries.push(Json::object(entry))
  }
  let approvals = read_approvals({ "approvals": Json::array(entries) })
  // A caller may have edited arrays in the public report for display.
  apply_approvals_on(compare(self.original, self.proposed), approvals, as_of)
}
