///|
/// Each step shows changes since the preceding release and cases still
/// different from the initial release, including previously restored cases.
pub struct HistoryStep {
  release : String
  changes : Report
  introduced : Array[String]
  restored : Array[String]
  recurring : Array[String]
  active : Array[String]
}

///|
pub struct ReleaseHistory {
  initial : String
  steps : Array[HistoryStep]
}

///|
pub fn ReleaseHistory::to_json(self : ReleaseHistory) -> Json {
  let steps : Array[Json] = self.steps.map(step => {
    "release": Json::string(step.release),
    "changes": step.changes.to_json(),
    "introduced": @json.to_json(step.introduced),
    "restored": @json.to_json(step.restored),
    "recurring": @json.to_json(step.recurring),
    "active": @json.to_json(step.active),
  })
  { "initial": Json::string(self.initial), "steps": Json::array(steps) }
}

///|
/// Supply oldest first. Each case is counted once even if many bindings change.
pub fn trace_releases(
  releases : Array[ReleaseBaseline],
) -> ReleaseHistory raise AuditError {
  guard releases.length() >= 2 else {
    raise invalid("history", "supply at least two releases, oldest first")
  }
  ignore(sorted_names(releases.map(r => r.release), "history"))
  let first = releases[0]
  let steps = []
  let seen : Map[String, Unit] = Map([])
  let mut previous : Map[String, Unit] = Map([])
  for i in 1..<releases.length() {
    let current = releases[i]
    let relative = compare(first.snapshot, current.snapshot) catch {
      error => raise invalid("history/" + current.release, "\{error}")
    }
    let changes = if i == 1 {
      relative
    } else {
      compare(releases[i - 1].snapshot, current.snapshot)
    }
    let now : Map[String, Unit] = Map([])
    let active = []
    let introduced = []
    let recurring = []
    let restored = []
    for finding in relative.findings {
      let id = finding.case_id
      if now.contains(id) {
        continue
      }
      now[id] = ()
      active.push(id)
      if !seen.contains(id) {
        introduced.push(id)
        seen[id] = ()
      } else if !previous.contains(id) {
        recurring.push(id)
      }
    }
    for id in previous.keys() {
      if !now.contains(id) {
        restored.push(id)
      }
    }
    restored.sort()
    steps.push({
      release: current.release,
      changes,
      introduced,
      restored,
      recurring,
      active,
    })
    previous = now
  }
  { initial: first.release, steps, }
}
