///|
/// Exact case IDs can tighten the global risk threshold.
struct RiskPolicy {
  threshold : RiskLevel
  cases : Map[String, RiskLevel]
}

///|
pub struct PolicyDecision {
  risk : RiskItem
  threshold : RiskLevel
  overridden : Bool
  blocking : Bool
}

///|
pub struct PolicyReport {
  checked_cases : Int32
  decisions : Array[PolicyDecision]
}

///|
pub fn PolicyReport::passes(self : PolicyReport) -> Bool {
  !self.decisions.iter().any(d => d.blocking)
}

///|
pub fn PolicyReport::to_json(self : PolicyReport) -> Json {
  let decisions : Array[Json] = self.decisions.map(d => {
    "level": Json::string(d.risk.level.label()),
    "reason": Json::string(d.risk.reason.label()),
    "threshold": Json::string(d.threshold.label()),
    "overridden": Json::boolean(d.overridden),
    "blocking": Json::boolean(d.blocking),
    "finding": d.risk.finding.to_json(),
  })
  {
    "passes": Json::boolean(self.passes()),
    "checked_cases": @json.to_json(self.checked_cases),
    "decisions": Json::array(decisions),
  }
}

///|
fn policy_level(value : Json, path : String) -> RiskLevel raise AuditError {
  match as_text(value, path) {
    "review" => Review
    "high" => High
    "critical" => Critical
    _ => raise invalid(path, "expected review, high or critical")
  }
}

///|
/// Parse a strict JSON object with threshold and cases. Duplicate keys fail.
pub fn RiskPolicy::from_json(text : StringView) -> RiskPolicy raise AuditError {
  let root = as_object(read_json(text), "$")
  verify_keys(root, ["threshold", "cases"], "$")
  let threshold = policy_level(root["threshold"], "$/threshold")
  let cases : Map[String, RiskLevel] = Map([])
  for id, raw in as_object(root["cases"], "$/cases") {
    guard !id.is_empty() else { raise invalid("$/cases", "empty case ID") }
    let path = "$/cases/" + Json::string(id).stringify()
    let level = policy_level(raw, path)
    guard threshold.blocks(level) else {
      raise invalid(path, "case threshold cannot relax the global gate")
    }
    cases[id] = level
  }
  { threshold, cases, }
}

///|
pub fn RiskPolicy::to_json(self : RiskPolicy) -> Json {
  let cases : Map[String, Json] = Map([])
  let ids = self.cases.keys().to_array()
  ids.sort()
  for id in ids {
    cases[id] = Json::string(self.cases[id].label())
  }
  {
    "threshold": Json::string(self.threshold.label()),
    "cases": Json::object(cases),
  }
}

///|
/// Validate all selectors against the entire suite, including unchanged cases.
pub fn RiskPolicy::evaluate(
  self : RiskPolicy,
  baseline : Snapshot,
  candidate : Snapshot,
) -> PolicyReport raise AuditError {
  let report = compare(baseline, candidate)
  let known : Map[String, Unit] = Map([])
  for row in baseline.rows {
    known[row.input.id] = ()
  }
  let ids = self.cases.keys().to_array()
  ids.sort()
  for id in ids {
    guard known.contains(id) else {
      raise invalid(
        "$/cases",
        "unknown case ID " + Json::string(id).stringify(),
      )
    }
  }
  let risk = assess_risk(report, threshold=self.threshold)
  let decisions : Array[PolicyDecision] = risk.items.map(item => {
    let selected = self.cases.get(item.finding.case_id)
    let threshold = selected.unwrap_or(self.threshold)
    {
      risk: item,
      threshold,
      overridden: selected is Some(_),
      blocking: item.level.blocks(threshold),
    }
  })
  { checked_cases: report.checked_cases, decisions, }
}
