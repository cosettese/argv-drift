///|
/// Source identifiers supplied by the capture workflow.
pub(all) struct CaptureIdentity {
  tool : String
  revision : String
  collector : String
}

///|
/// A snapshot bound to a source identity and a canonical case-suite digest.
pub struct Evidence {
  identity : CaptureIdentity
  suite_sha256 : String
  snapshot : Snapshot
}

///|
/// Expected source identifiers and suite digest supplied independently.
pub(all) struct EvidenceExpectation {
  tool : String
  baseline_revision : String
  candidate_revision : String
  collector : String
  suite_sha256 : String
}

///|
pub struct EvidenceReview {
  priv original : Snapshot
  priv proposed : Snapshot
  baseline : CaptureIdentity
  candidate : CaptureIdentity
  suite_sha256 : String
  report : Report
}

///|
fn validate_identity(identity : CaptureIdentity) -> Unit raise AuditError {
  for
    (name, value) in [
      ("tool", identity.tool),
      ("collector", identity.collector),
    ] {
    guard !value.is_empty() &&
      value.length() <= 256 &&
      value.iter().all(c => c >= '!' && c <= '~') else {
      raise invalid(
        "identity/" + name,
        "expected 1 to 256 printable ASCII characters without spaces",
      )
    }
  }
  let revision = identity.revision
  guard (revision.length() == 40 || revision.length() == 64) &&
    revision.iter().all(c => (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) else {
    raise invalid(
      "identity/revision", "expected a full lowercase Git commit hash",
    )
  }
}

///|
fn hash_cases(cases : Array[Case]) -> String {
  let rows : Array[Json] = cases.map(input => {
    "id": Json::string(input.id),
    "argv": @json.to_json(input.argv),
    "fields": @json.to_json(input.fields),
  })
  let document : Json = {
    "format": Json::string("argv-drift/case-suite-v1"),
    "cases": Json::array(rows),
  }
  @crypto.bytes_to_hex_string(
    @crypto.sha256(@utf8.encode(document.stringify())),
  )
}

///|
/// Hash the canonical suite. Case order, JSON whitespace and field order
/// are immaterial. Argument order and literal values are retained.
pub fn suite_sha256(cases : Array[Case]) -> String raise AuditError {
  hash_cases(validate_cases(cases))
}

///|
pub fn Evidence::attach(
  snapshot : Snapshot,
  identity : CaptureIdentity,
) -> Evidence raise AuditError {
  validate_identity(identity)
  {
    snapshot,
    identity,
    suite_sha256: hash_cases(snapshot.rows.map(row => row.input)),
  }
}

///|
fn identity_json(identity : CaptureIdentity) -> Json {
  {
    "tool": Json::string(identity.tool),
    "revision": Json::string(identity.revision),
    "collector": Json::string(identity.collector),
  }
}

///|
pub fn Evidence::to_json(self : Evidence) -> Json {
  {
    "format": Json::string("argv-drift/evidence-v1"),
    "identity": identity_json(self.identity),
    "suite_sha256": Json::string(self.suite_sha256),
    "snapshot": self.snapshot.to_json(),
  }
}

///|
/// Read an envelope and recalculate the suite digest from its snapshot.
pub fn Evidence::from_json(text : StringView) -> Evidence raise AuditError {
  let doc = as_object(read_json(text), "$")
  verify_keys(doc, ["format", "identity", "suite_sha256", "snapshot"], "$")
  guard required(doc, "format", "$") is String("argv-drift/evidence-v1") else {
    raise invalid("$/format", "expected argv-drift/evidence-v1")
  }
  let fields = as_object(required(doc, "identity", "$"), "$/identity")
  verify_keys(fields, ["tool", "revision", "collector"], "$/identity")
  let identity : CaptureIdentity = {
    tool: as_text(required(fields, "tool", "$/identity"), "$/identity/tool"),
    revision: as_text(
      required(fields, "revision", "$/identity"),
      "$/identity/revision",
    ),
    collector: as_text(
      required(fields, "collector", "$/identity"),
      "$/identity/collector",
    ),
  }
  let expected_hash = as_text(
    required(doc, "suite_sha256", "$"),
    "$/suite_sha256",
  )
  let evidence = Evidence::attach(
    read_snapshot(required(doc, "snapshot", "$")),
    identity,
  )
  guard evidence.suite_sha256 == expected_hash else {
    raise invalid(
      "$/suite_sha256", "digest does not match the captured case suite",
    )
  }
  evidence
}

///|
fn expect_value(
  actual : String,
  expected : String,
  at : String,
) -> Unit raise AuditError {
  guard actual == expected else {
    raise invalid(
      at,
      "expected \{Json::string(expected).stringify()}, observed \{Json::string(actual).stringify()}",
    )
  }
}

///|
/// Verify both capture identities and suite digests before comparing results.
pub fn verify_evidence(
  baseline : Evidence,
  candidate : Evidence,
  expected : EvidenceExpectation,
) -> EvidenceReview raise AuditError {
  expect_value(
    baseline.identity.revision,
    expected.baseline_revision,
    "baseline/identity/revision",
  )
  expect_value(
    candidate.identity.revision,
    expected.candidate_revision,
    "candidate/identity/revision",
  )
  for (role, observed) in [("baseline", baseline), ("candidate", candidate)] {
    expect_value(observed.identity.tool, expected.tool, role + "/identity/tool")
    expect_value(
      observed.identity.collector,
      expected.collector,
      role + "/identity/collector",
    )
    expect_value(
      observed.suite_sha256,
      expected.suite_sha256,
      role + "/suite_sha256",
    )
  }
  {
    original: baseline.snapshot,
    proposed: candidate.snapshot,
    baseline: baseline.identity,
    candidate: candidate.identity,
    suite_sha256: expected.suite_sha256,
    report: compare(baseline.snapshot, candidate.snapshot),
  }
}

///|
fn EvidenceReview::metadata(self : EvidenceReview) -> Json {
  {
    "baseline": identity_json(self.baseline),
    "candidate": identity_json(self.candidate),
    "suite_sha256": Json::string(self.suite_sha256),
  }
}

///|
pub fn EvidenceReview::to_json(self : EvidenceReview) -> Json {
  { "evidence": self.metadata(), "report": self.report.to_json() }
}

///|
pub fn EvidenceReview::to_markdown(self : EvidenceReview) -> String {
  let out = StringBuilder()
  out.write_string(
    "# Release compatibility\n\n## Verified capture identity\n\n",
  )
  write_review_json(out, self.metadata())
  out.write_string("## Comparison\n\n")
  write_comparison(out, self.report, "###")
  out.to_string()
}
