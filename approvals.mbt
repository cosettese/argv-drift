///|
/// The exact evidence of one deliberately accepted change, with its rationale.
pub struct Approval {
  reason : String
  priv finding : Json
}

///|
pub fn Approval::for_finding(finding : Finding, reason : String) -> Approval {
  { reason, finding: finding.to_json(), }
}

///|
pub fn Approval::to_json(self : Approval) -> Json {
  { "reason": Json::string(self.reason), "finding": self.finding }
}

///|
pub struct ApprovalReview {
  checked_cases : Int32
  accepted : Array[Approval]
  unapproved : Array[Finding]
}

///|
pub fn ApprovalReview::passes(self : ApprovalReview) -> Bool {
  self.unapproved.is_empty()
}

///|
pub fn ApprovalReview::to_json(self : ApprovalReview) -> Json {
  {
    "passes": Json::boolean(self.passes()),
    "checked_cases": @json.to_json(self.checked_cases),
    "accepted": Json::array(self.accepted.map(approval => approval.to_json())),
    "unapproved": Json::array(self.unapproved.map(finding => finding.to_json())),
  }
}

///|
fn finding_identity(finding : Json, at : String) -> String raise AuditError {
  let obj = as_object(finding, at)
  verify_keys(obj, ["case_id", "argv", "kind", "field", "before", "after"], at)
  let id = as_text(required(obj, "case_id", at), at + "/case_id")
  guard !id.is_empty() else { raise invalid(at + "/case_id", "empty case ID") }
  ignore(text_array(required(obj, "argv", at), at + "/argv"))
  let field = required(obj, "field", at)
  let kind = as_text(required(obj, "kind", at), at + "/kind")
  match (kind, field) {
    ("binding_changed", String(name)) if !name.is_empty() => ()
    ("outcome_changed" | "rejection_changed" | "route_changed", Null) => ()
    _ => raise invalid(at, "unsupported change kind or invalid field")
  }
  Json::array([Json::string(id), Json::string(kind), field]).stringify()
}

///|
// Compare maps structurally, but keep number spelling exact. The report
// emits integers, and a JSON decimal rounded to the same value is different.
fn same_evidence(expected : Json, actual : Json) -> Bool {
  match (expected, actual) {
    (Object(left), Object(right)) => {
      if left.length() != right.length() {
        return false
      }
      for key, value in left {
        guard right.get(key) is Some(other) && same_evidence(value, other) else {
          return false
        }
      }
      true
    }
    (Array(left), Array(right)) => {
      if left.length() != right.length() {
        return false
      }
      for index, value in left {
        if !same_evidence(value, right[index]) {
          return false
        }
      }
      true
    }
    (Number(_, ..), Number(_, ..)) => expected.stringify() == actual.stringify()
    _ => expected == actual
  }
}

///|
/// Read a strict approval document. The finding object is copied from the
/// JSON report. Duplicate, stale and changed evidence fail the gate.
pub fn approvals_from_json(
  text : StringView,
) -> Array[Approval] raise AuditError {
  let doc = as_object(read_json(text), "$")
  verify_keys(doc, ["approvals"], "$")
  let approvals = []
  for index, item in as_array(required(doc, "approvals", "$"), "$/approvals") {
    let at = "$/approvals/\{index}"
    let fields = as_object(item, at)
    verify_keys(fields, ["reason", "finding"], at)
    let reason = as_text(required(fields, "reason", at), at + "/reason")
    guard !reason.trim().is_empty() else {
      raise invalid(at + "/reason", "supply a reason for the approval")
    }
    let finding = required(fields, "finding", at)
    ignore(finding_identity(finding, at + "/finding"))
    approvals.push({ reason, finding, })
  }
  approvals
}

///|
/// Apply only exact, justified approvals to the report. An approval that
/// matches no finding is a configuration error, including resolved drift.
pub fn apply_approvals(
  report : Report,
  approvals : Array[Approval],
) -> ApprovalReview raise AuditError {
  let requested : Map[String, Approval] = Map([])
  let identities = []
  for index, approval in approvals {
    let at = "approvals/\{index}"
    guard !approval.reason.trim().is_empty() else {
      raise invalid(at, "supply a reason for the approval")
    }
    let identity = finding_identity(approval.finding, at)
    guard !requested.contains(identity) else {
      raise invalid(at, "duplicate approval for " + identity)
    }
    requested[identity] = approval
    identities.push(identity)
  }
  let accepted = []
  let unapproved = []
  for finding in report.findings {
    let actual = finding.to_json()
    let identity = finding_identity(actual, "report")
    match requested.get(identity) {
      None => unapproved.push(finding)
      Some(approval) => {
        guard same_evidence(approval.finding, actual) else {
          raise invalid(
            "approvals",
            "the approved evidence has changed for " + identity,
          )
        }
        requested.remove(identity)
        accepted.push(approval)
      }
    }
  }
  for identity in identities {
    if requested.contains(identity) {
      raise invalid("approvals", "no current finding for " + identity)
    }
  }
  { checked_cases: report.checked_cases, accepted, unapproved, }
}
