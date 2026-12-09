///|
/// A literal replacement at a zero-based index in the original argv.
pub(all) struct TokenEdit {
  index : Int32
  expected : String
  replacement : String
}

///|
pub(all) struct MigrationRule {
  case_id : String
  edits : Array[TokenEdit]
}

///|
/// A proposed argv and the differences still observed after reparsing it.
pub struct Migration {
  case_id : String
  original_argv : Array[String]
  candidate_argv : Array[String]
  findings : Array[Finding]
}

///|
/// True when the candidate reproduces the recorded route and bindings.
pub fn Migration::verified(self : Migration) -> Bool {
  self.findings.is_empty()
}

///|
pub fn Migration::to_json(self : Migration) -> Json {
  {
    "case_id": Json::string(self.case_id),
    "original_argv": @json.to_json(self.original_argv),
    "candidate_argv": @json.to_json(self.candidate_argv),
    "verified": Json::boolean(self.verified()),
    "findings": Json::array(self.findings.map(finding => finding.to_json())),
  }
}

///|
fn rewrite_argv(
  input : Case,
  edits : Array[TokenEdit],
) -> Array[String] raise AuditError {
  let at = "migration \{input.id}/edits"
  guard !edits.is_empty() else {
    raise invalid(at, "at least one edit is required")
  }
  let touched : Map[Int32, Unit] = Map([])
  let proposed = input.argv.copy()
  for edit in edits {
    let path = "\{at}/\{edit.index}"
    guard input.argv.get(edit.index) is Some(token) else {
      raise invalid(path, "index is outside the original argv")
    }
    guard !touched.contains(edit.index) else {
      raise invalid(path, "multiple edits address this token")
    }
    guard token == edit.expected else {
      raise invalid(path, "expected token does not match the baseline")
    }
    guard token != edit.replacement else {
      raise invalid(path, "replacement must change the token")
    }
    guard !edit.replacement.contains("\u0000") else {
      raise invalid(path, "NUL cannot occur in argv")
    }
    touched[edit.index] = ()
    proposed[edit.index] = edit.replacement
  }
  proposed
}

///|
priv struct PlannedCase {
  old : Row
  rewritten : Case
}

///|
/// A reusable migration suite tied to the baseline and literal edit rules.
pub struct MigrationPlan {
  priv cases : Array[PlannedCase]
}

///|
/// Build a migration suite before contacting a candidate parser.
pub fn plan_migrations(
  baseline : Snapshot,
  rules : Array[MigrationRule],
) -> MigrationPlan raise AuditError {
  guard !rules.is_empty() else {
    raise invalid("migrations", "at least one rule is required")
  }
  let cases : Map[String, Row] = Map([])
  for row in baseline.rows {
    cases[row.input.id] = row
  }
  let planned : Map[String, Array[String]] = Map([])
  for rule in rules {
    let at = "migration \{rule.case_id}"
    guard cases.get(rule.case_id) is Some(old) else {
      raise invalid(at, "unknown baseline case")
    }
    guard !planned.contains(rule.case_id) else {
      raise invalid(at, "duplicate rule for this case")
    }
    guard old.observation is Parsed(..) else {
      raise invalid(at, "baseline case must have parsed")
    }
    planned[rule.case_id] = rewrite_argv(old.input, rule.edits)
  }
  let cases = []
  for old in baseline.rows {
    if planned.get(old.input.id) is Some(argv) {
      cases.push({ old, rewritten: { ..old.input, argv, }, })
    }
  }
  { cases, }
}

///|
/// Export the exact rewritten case suite for capture on a separate build.
pub fn MigrationPlan::cases_json(self : MigrationPlan) -> Json {
  {
    "cases": Json::array(
      self.cases.map(item => {
        "id": Json::string(item.rewritten.id),
        "argv": @json.to_json(item.rewritten.argv),
        "fields": @json.to_json(item.rewritten.fields),
      }),
    ),
  }
}

///|
/// Verify a separately captured suite. Every rewritten argv and observed
/// field must match the plan before its parser behavior is used as evidence.
pub fn MigrationPlan::verify(
  self : MigrationPlan,
  candidate : Snapshot,
) -> Array[Migration] raise AuditError {
  let old_by_rewritten_argv : Snapshot = {
    rows: self.cases.map(item => {
      input: item.rewritten,
      observation: item.old.observation,
    }),
  }
  let report = compare(old_by_rewritten_argv, candidate)
  let findings : Map[String, Array[Finding]] = Map([])
  for finding in report.findings {
    let bucket = findings.get_or_init(finding.case_id, () => [])
    bucket.push(finding)
  }
  self.cases.map(item => {
    let original = item.old.input.argv
    let case_id = item.old.input.id
    {
      case_id,
      original_argv: original.copy(),
      candidate_argv: item.rewritten.argv.copy(),
      findings: findings
      .get(case_id)
      .unwrap_or([])
      .map(finding => { ..finding, argv: original.copy(), }),
    }
  })
}

///|
/// Reparse explicit token replacements against a candidate parser.
/// Verification requires an identical recorded route, values and sources.
pub fn audit_migrations(
  baseline : Snapshot,
  rules : Array[MigrationRule],
  evaluate : (ArrayView[String], ArrayView[String]) -> Observation raise,
) -> Array[Migration] raise {
  let plan = plan_migrations(baseline, rules)
  let capture_cases = plan.cases.map(item => item.rewritten)
  plan.verify(capture(capture_cases, evaluate))
}

///|
/// Read the literal replacements from a strict JSON migration document.
pub fn migration_rules_from_json(
  text : StringView,
) -> Array[MigrationRule] raise AuditError {
  let doc = as_object(read_json(text), "$")
  verify_keys(doc, ["migrations"], "$")
  let rules = []
  for index, item in as_array(required(doc, "migrations", "$"), "$/migrations") {
    let at = "$/migrations/\{index}"
    let rule = as_object(item, at)
    verify_keys(rule, ["case_id", "edits"], at)
    let case_id = as_text(required(rule, "case_id", at), at + "/case_id")
    let edits = []
    for offset, item in as_array(required(rule, "edits", at), at + "/edits") {
      let at = at + "/edits/\{offset}"
      let edit = as_object(item, at)
      verify_keys(edit, ["index", "expected", "replacement"], at)
      guard read_integer(required(edit, "index", at), at + "/index")
        is Some(index) else {
        raise invalid(at + "/index", "expected a zero-based token index")
      }
      edits.push({
        index,
        expected: as_text(required(edit, "expected", at), at + "/expected"),
        replacement: as_text(
          required(edit, "replacement", at),
          at + "/replacement",
        ),
      })
    }
    rules.push({ case_id, edits, })
  }
  rules
}
