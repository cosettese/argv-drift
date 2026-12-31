///|
/// The exact evidence of one deliberately accepted change, with its rationale.
pub struct Approval {
  reason : String
  expires_on : String?
  priv finding : Json
}

///|
pub fn Approval::for_finding(finding : Finding, reason : String) -> Approval {
  { reason, expires_on: None, finding: finding.to_json(), }
}

///|
/// Set an inclusive, Gregorian policy date in YYYY-MM-DD form.
pub fn Approval::with_expiry(
  self : Approval,
  expires_on : String,
) -> Approval raise AuditError {
  validate_approval_date(expires_on, "expires_on")
  { ..self, expires_on: Some(expires_on), }
}

///|
pub fn Approval::to_json(self : Approval) -> Json {
  let fields : Map[String, Json] = {
    "reason": Json::string(self.reason),
    "finding": copy_evidence(self.finding),
  }
  if self.expires_on is Some(date) {
    fields["expires_on"] = Json::string(date)
  }
  Json::object(fields)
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
/// Include full-width and no-break spaces, which String::trim leaves in place.
fn is_blank(reason : String) -> Bool {
  reason.iter().all(c => c.is_whitespace())
}

///|
/// Read a strict approval document. The finding object is copied from the
/// JSON report. Duplicate, stale and changed evidence fail the gate.
pub fn approvals_from_json(
  text : StringView,
) -> Array[Approval] raise AuditError {
  read_approvals(read_json(text))
}

///|
fn read_approvals(value : Json) -> Array[Approval] raise AuditError {
  let doc = as_object(value, "$")
  verify_keys(doc, ["approvals"], "$")
  let approvals = []
  for index, item in as_array(required(doc, "approvals", "$"), "$/approvals") {
    let at = "$/approvals/\{index}"
    let fields = as_object(item, at)
    let expires_on = if fields.get("expires_on") is Some(value) {
      verify_keys(fields, ["reason", "finding", "expires_on"], at)
      let date = as_text(value, at + "/expires_on")
      validate_approval_date(date, at + "/expires_on")
      Some(date)
    } else {
      verify_keys(fields, ["reason", "finding"], at)
      None
    }
    let reason = as_text(required(fields, "reason", at), at + "/reason")
    guard !is_blank(reason) else {
      raise invalid(at + "/reason", "supply a reason for the approval")
    }
    let finding = required(fields, "finding", at)
    ignore(finding_identity(finding, at + "/finding"))
    approvals.push({ reason, finding, expires_on, })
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
  apply_approval_policy(report, approvals, None)
}

///|
/// Apply approvals on a specific policy date. Approvals remain valid through
/// the stated expiry date. The caller supplies the day for reproducible runs.
pub fn apply_approvals_on(
  report : Report,
  approvals : Array[Approval],
  as_of : String,
) -> ApprovalReview raise AuditError {
  validate_approval_date(as_of, "as_of")
  apply_approval_policy(report, approvals, Some(as_of))
}

///|
fn apply_approval_policy(
  report : Report,
  approvals : Array[Approval],
  as_of : String?,
) -> ApprovalReview raise AuditError {
  let requested : Map[String, Approval] = Map([])
  let identities = []
  for index, approval in approvals {
    let at = "approvals/\{index}"
    guard !is_blank(approval.reason) else {
      raise invalid(at, "supply a reason for the approval")
    }
    let identity = finding_identity(approval.finding, at)
    if approval.expires_on is Some(expiry) {
      guard as_of is Some(day) else {
        raise invalid(at, "expiring approvals require an explicit policy date")
      }
      guard day <= expiry else {
        raise invalid(at, "approval for " + identity + " expired on " + expiry)
      }
    }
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
