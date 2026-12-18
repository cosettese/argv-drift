///|
/// Attempts include the initial pair of parses. Indices refer to the original argv.
pub struct Reduction {
  reduced : Case
  kept_indices : Array[Int32]
  attempts : Int32
  complete : Bool
  report : Report
}

///|
pub fn Reduction::to_json(self : Reduction) -> Json {
  {
    "suite": case_document([self.reduced]),
    "kept_indices": @json.to_json(self.kept_indices),
    "attempts": @json.to_json(self.attempts),
    "complete": Json::boolean(self.complete),
    "report": self.report.to_json(),
  }
}

///|
priv struct Replay {
  before : Observation
  after : Observation
  report : Report
}

///|
fn replay_pair(
  input : Case,
  baseline : (ArrayView[String], ArrayView[String]) -> Observation raise,
  candidate : (ArrayView[String], ArrayView[String]) -> Observation raise,
) -> Replay raise {
  let left = capture([input], baseline)
  let right = capture([input], candidate)
  {
    before: left.rows[0].observation,
    after: right.rows[0].observation,
    report: compare(left, right),
  }
}

///|
/// A rejection with another message could refer to a different unknown flag.
fn same_context(left : Observation, right : Observation) -> Bool {
  match (left, right) {
    (Parsed(route=a, ..), Parsed(route=b, ..)) => a == b
    (Rejected(code=a, message=x), Rejected(code=b, message=y)) =>
      a == b && x == y
    (Help, Help) | (Version, Version) => true
    _ => false
  }
}

///|
fn Replay::matches(self : Replay, target : Finding, original : Replay) -> Bool {
  same_context(self.before, original.before) &&
  same_context(self.after, original.after) &&
  self.report.findings
  .iter()
  .any(f => {
    f.kind == target.kind &&
    f.field == target.field &&
    (
      f.kind == OutcomeChanged ||
      (
        same_evidence(f.before, target.before) &&
        same_evidence(f.after, target.after)
      )
    )
  })
}

///|
/// Replay deterministic observers and delete contiguous chunks, ending with
/// a complete single-token pass. A budget stop returns the last verified case.
pub fn minimize_regression(
  input : Case,
  target : Finding,
  baseline : (ArrayView[String], ArrayView[String]) -> Observation raise,
  candidate : (ArrayView[String], ArrayView[String]) -> Observation raise,
  budget~ : Int32 = 256,
) -> Reduction raise {
  guard budget > 0 else {
    raise invalid("budget", "expected at least one replay")
  }
  guard input.id == target.case_id && input.argv == target.argv else {
    raise invalid("target", "finding must belong to the supplied case and argv")
  }
  let initial = replay_pair(input, baseline, candidate)
  guard initial.report.findings
    .iter()
    .any(f => {
      f.kind == target.kind &&
      f.field == target.field &&
      same_evidence(f.before, target.before) &&
      same_evidence(f.after, target.after)
    }) else {
    raise invalid(
      "target", "cannot reproduce finding; check both parsers and observed fields",
    )
  }
  let mut kept = Array::makei(input.argv.length(), i => i)
  let mut best = {
    ..input,
    argv: input.argv.copy(),
    fields: input.fields.copy(),
  }
  let mut report = initial.report
  let mut attempts = 1
  let mut width = kept.length()
  let mut start = 0
  while width > 0 {
    if start > kept.length() - width {
      if width == 1 {
        break
      }
      width = width / 2 + width % 2
      start = 0
      continue
    }
    if attempts == budget {
      return {
        reduced: best,
        kept_indices: kept,
        attempts,
        complete: false,
        report,
      }
    }
    let end = start + width
    let remaining = [..kept[:start], ..kept[end:]]
    let trial = { ..best, argv: remaining.map(i => input.argv[i]), }
    let replay = replay_pair(trial, baseline, candidate)
    attempts += 1
    if replay.matches(target, initial) {
      kept = remaining
      best = trial
      report = replay.report
      width = Int32::min(width, kept.length())
      start = 0
    } else {
      start += 1
    }
  }
  { reduced: best, kept_indices: kept, attempts, complete: true, report, }
}
