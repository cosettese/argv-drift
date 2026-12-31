///|
/// Ordered from the most inclusive gate to the most selective.
#derive(Eq, Debug)
pub(all) enum RiskLevel {
  Review
  High
  Critical
}

///|
#derive(Eq, Debug)
pub(all) enum RiskReason {
  CommandRejected
  OutcomeTransition
  RejectionCode
  RouteRedirect
  PossibleRebinding
  TypeChange
  DefaultChange
  SourceChange
  ValueChange
}

///|
pub struct RiskItem {
  finding : Finding
  level : RiskLevel
  reason : RiskReason
}

///|
pub struct RiskReport {
  checked_cases : Int32
  threshold : RiskLevel
  items : Array[RiskItem]
}

///|
fn RiskLevel::label(self : RiskLevel) -> String {
  match self {
    Review => "review"
    High => "high"
    Critical => "critical"
  }
}

///|
fn RiskReason::label(self : RiskReason) -> String {
  match self {
    CommandRejected => "command_rejected"
    OutcomeTransition => "outcome_transition"
    RejectionCode => "rejection_code"
    RouteRedirect => "route_redirect"
    PossibleRebinding => "possible_rebinding"
    TypeChange => "type_change"
    DefaultChange => "default_change"
    SourceChange => "source_change"
    ValueChange => "value_change"
  }
}

///|
fn RiskReason::level(self : RiskReason) -> RiskLevel {
  match self {
    RouteRedirect | PossibleRebinding => Critical
    RejectionCode | SourceChange => Review
    CommandRejected
    | OutcomeTransition
    | TypeChange
    | DefaultChange
    | ValueChange => High
  }
}

///|
fn is_explicit(value : Json) -> Bool {
  value is { "source": String("argv"), .. }
}

///|
/// Text of the argv values in one side of a binding change. Flags carry no
/// distinguishing text, so they never identify a moved value.
fn explicit_tokens(value : Json) -> Array[String] {
  guard is_explicit(value) else { return [] }
  match value {
    { "value": String(text), .. } => [text]
    { "value": Number(_, ..) as number, .. } => [number.stringify()]
    { "value": Array(items), .. } =>
      items.filter_map(item => {
        if item is String(text) {
          Some(text)
        } else {
          None
        }
      })
    _ => []
  }
}

///|
/// An explicit value left one field and appeared in another. This also finds
/// swapped options and operands, where both fields keep the argv source.
fn moved_between(left : Finding, right : Finding) -> Bool {
  let kept = explicit_tokens(left.after)
  let had = explicit_tokens(right.before)
  let gained = explicit_tokens(right.after)
  explicit_tokens(left.before)
  .iter()
  .any(token => {
    !kept.contains(token) && gained.contains(token) && !had.contains(token)
  })
}

///|
/// A pair is evidence of a possible reassignment, not proof of token ownership.
fn classify_change(change : Finding, paired : Bool, moved : Bool) -> RiskReason {
  match change.kind {
    RouteChanged => RouteRedirect
    RejectionChanged => RejectionCode
    OutcomeChanged =>
      if change.before is { "outcome": String("parsed"), .. } &&
        change.after is { "outcome": String("rejected"), .. } {
        CommandRejected
      } else {
        OutcomeTransition
      }
    BindingChanged => {
      if moved ||
        (paired && is_explicit(change.before) != is_explicit(change.after)) {
        return PossibleRebinding
      }
      match (change.before, change.after) {
        (
          { "kind": String(old), "value": left, .. },
          { "kind": String(new_kind), "value": right, .. },
        ) => {
          if old != new_kind {
            return TypeChange
          }
          if same_evidence(left, right) {
            return SourceChange
          }
          if change.before is { "source": String("default"), .. } ||
            change.after is { "source": String("default"), .. } {
            return DefaultChange
          }
          ValueChange
        }
        _ => ValueChange
      }
    }
  }
}

///|
/// Classify every difference, correlating lost, gained and moved argv bindings
/// only within a single invocation. The threshold affects the verdict alone.
pub fn assess_risk(
  report : Report,
  threshold~ : RiskLevel = Review,
) -> RiskReport {
  let lost : Map[String, Unit] = Map([])
  let gained : Map[String, Unit] = Map([])
  let bindings : Map[String, Array[Finding]] = Map([])
  for change in report.findings {
    if change.kind != BindingChanged {
      continue
    }
    bindings.get_or_init(change.case_id, () => []).push(change)
    match (is_explicit(change.before), is_explicit(change.after)) {
      (true, false) => lost[change.case_id] = ()
      (false, true) => gained[change.case_id] = ()
      _ => ()
    }
  }
  let items = report.findings.map(change => {
    let paired = lost.contains(change.case_id) &&
      gained.contains(change.case_id)
    let moved = change.kind == BindingChanged &&
      bindings[change.case_id]
      .iter()
      .any(other => {
        other.field != change.field &&
        (moved_between(change, other) || moved_between(other, change))
      })
    let reason = classify_change(change, paired, moved)
    { finding: change, level: reason.level(), reason, }
  })
  { checked_cases: report.checked_cases, threshold, items, }
}

///|
fn RiskLevel::blocks(self : RiskLevel, threshold : RiskLevel) -> Bool {
  match threshold {
    Review => true
    High => self != Review
    Critical => self == Critical
  }
}

///|
pub fn RiskReport::passes(self : RiskReport) -> Bool {
  !self.items.iter().any(item => item.level.blocks(self.threshold))
}

///|
pub fn RiskReport::to_json(self : RiskReport) -> Json {
  let items : Array[Json] = self.items.map(item => {
    "level": Json::string(item.level.label()),
    "reason": Json::string(item.reason.label()),
    "blocking": Json::boolean(item.level.blocks(self.threshold)),
    "finding": item.finding.to_json(),
  })
  {
    "passes": Json::boolean(self.passes()),
    "threshold": Json::string(self.threshold.label()),
    "checked_cases": @json.to_json(self.checked_cases),
    "items": Json::array(items),
  }
}
