///|
#derive(Eq, Debug)
pub(all) enum ChangeKind {
  OutcomeChanged
  RejectionChanged
  RouteChanged
  BindingChanged
}

///|
/// Evidence of one difference for a stable case ID.
#derive(Debug)
pub struct Finding {
  case_id : String
  argv : Array[String]
  kind : ChangeKind
  field : String?
  before : Json
  after : Json
}

///|
pub struct Report {
  checked_cases : Int32
  findings : Array[Finding]
}

///|
pub fn Report::compatible(self : Report) -> Bool {
  self.findings.is_empty()
}

///|
/// Keep mutable JSON containers private to each export or approval.
fn copy_evidence(value : Json) -> Json {
  match value {
    Object(fields) => Json::object(fields.map((_, item) => copy_evidence(item)))
    Array(items) => Json::array(items.map(copy_evidence))
    _ => value
  }
}

///|
fn Finding::to_json(self : Finding) -> Json {
  let kind = match self.kind {
    OutcomeChanged => "outcome_changed"
    RejectionChanged => "rejection_changed"
    RouteChanged => "route_changed"
    BindingChanged => "binding_changed"
  }
  {
    "case_id": Json::string(self.case_id),
    "argv": @json.to_json(self.argv),
    "kind": Json::string(kind),
    "field": self.field.map(Json::string).unwrap_or(Json::null()),
    "before": copy_evidence(self.before),
    "after": copy_evidence(self.after),
  }
}

///|
/// A deterministic report intended for CI artifacts.
pub fn Report::to_json(self : Report) -> Json {
  {
    "compatible": Json::boolean(self.compatible()),
    "checked_cases": @json.to_json(self.checked_cases),
    "findings": Json::array(self.findings.map(finding => finding.to_json())),
  }
}

///|
fn record(
  out : Array[Finding],
  input : Case,
  kind : ChangeKind,
  before : Json,
  after : Json,
  field? : String,
) -> Unit {
  out.push({
    case_id: input.id,
    argv: input.argv.copy(),
    kind,
    field,
    before,
    after,
  })
}

///|
/// Check two snapshots of the same suite. Case coverage, argv and observed
/// field names must match exactly. A comparable regression is a report finding.
pub fn compare(
  baseline : Snapshot,
  candidate : Snapshot,
) -> Report raise AuditError {
  let findings = []
  // All snapshot constructors sort by unique ID. Delay extra-ID errors so
  // missing cases and mismatched arguments retain diagnostic precedence.
  let mut cursor = 0
  let mut extra = None
  for old in baseline.rows {
    let id = old.input.id
    while cursor < candidate.rows.length() &&
          candidate.rows[cursor].input.id < id {
      if extra is None {
        extra = Some(candidate.rows[cursor].input.id)
      }
      cursor += 1
    }
    guard cursor < candidate.rows.length() &&
      candidate.rows[cursor].input.id == id else {
      raise invalid(
        "candidate cases",
        "missing case " + Json::string(id).stringify(),
      )
    }
    let new = candidate.rows[cursor]
    cursor += 1
    guard old.input.argv == new.input.argv else {
      raise invalid(
        "case \{id}/argv",
        "candidate argv differs from the baseline",
      )
    }
    guard old.input.fields == new.input.fields else {
      raise invalid(
        "case \{id}/fields",
        "candidate field set differs from the baseline",
      )
    }
    match (old.observation, new.observation) {
      (Parsed(route=before, bindings=left), Parsed(route=after, bindings=right)) => {
        if before != after {
          record(
            findings,
            old.input,
            RouteChanged,
            @json.to_json(before),
            @json.to_json(after),
          )
        }
        for index, bound in left {
          let updated = right[index]
          if bound != updated {
            record(
              findings,
              old.input,
              BindingChanged,
              binding_json(bound),
              binding_json(updated),
              field=bound.name,
            )
          }
        }
      }
      (Rejected(code=before, ..), Rejected(code=after, ..)) =>
        if before != after {
          record(
            findings,
            old.input,
            RejectionChanged,
            observation_json(old.observation),
            observation_json(new.observation),
          )
        }
      (Help, Help) | (Version, Version) => ()
      (before, after) =>
        record(
          findings,
          old.input,
          OutcomeChanged,
          observation_json(before),
          observation_json(after),
        )
    }
  }
  if extra is None && cursor < candidate.rows.length() {
    extra = Some(candidate.rows[cursor].input.id)
  }
  if extra is Some(id) {
    raise invalid(
      "candidate cases",
      "unexpected case " + Json::string(id).stringify(),
    )
  }
  { checked_cases: baseline.rows.length(), findings, }
}
