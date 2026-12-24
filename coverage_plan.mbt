///|
/// A replay suite with all baseline cases and a subset of the probe pool.
pub struct CoveragePlan {
  suite : Array[Case]
  added : Array[String]
  skipped : Array[String]
  before : CoverageReport
  projected : CoverageReport
}

///|
pub fn CoveragePlan::to_json(self : CoveragePlan) -> Json {
  {
    "suite": case_document(self.suite),
    "added": @json.to_json(self.added),
    "skipped": @json.to_json(self.skipped),
    "before": self.before.to_json(),
    "projected": self.projected.to_json(),
  }
}

///|
/// Select the largest gain first, breaking ties by token count then ID.
fn choose_probes(
  rows : Array[Row],
  gaps : Array[CoverageGoal],
) -> Map[String, Unit] {
  let hits : Map[String, Array[Int32]] = Map([])
  let gains : Map[String, Int32] = Map([])
  for index, goal in gaps {
    for id in goal.witnesses {
      if hits.get(id) is Some(indices) {
        indices.push(index)
      } else {
        hits[id] = [index]
      }
      gains[id] = hits[id].length()
    }
  }
  let order = rows.filter(r => hits.contains(r.input.id))
  order.sort_by((a, b) => {
    let size = a.input.argv.length().compare(b.input.argv.length())
    if size == 0 {
      a.input.id.compare(b.input.id)
    } else {
      size
    }
  })
  let counts = Array::make(gaps.length(), 0)
  let selected = []
  while true {
    let mut gain = 0
    let mut best = ""
    for row in order {
      let id = row.input.id
      if gains[id] > gain {
        best = id
        gain = gains[id]
      }
    }
    if gain == 0 {
      break
    }
    selected.push(best)
    for index in hits[best] {
      if counts[index] == 0 {
        for id in gaps[index].witnesses {
          gains[id] = gains[id] - 1
        }
      }
      counts[index] += 1
    }
  }
  // Later choices can cover every goal of an earlier selection.
  let keep : Map[String, Unit] = Map([])
  for id in selected.rev() {
    if hits[id].iter().any(i => counts[i] == 1) {
      keep[id] = ()
    } else {
      for i in hits[id] {
        counts[i] -= 1
      }
    }
  }
  keep
}

///|
/// Use plan_coverage(base, probes, targets).suite to replay all selected cases.
/// Both snapshots must come from the same parser and environment.
pub fn plan_coverage(
  baseline : Snapshot,
  probes : Snapshot,
  targets : Array[CoverageTarget],
) -> CoveragePlan raise AuditError {
  let before = analyze_coverage(baseline, targets)
  let pool = analyze_coverage(probes, targets)
  let existing : Map[String, Row] = Map([])
  for row in baseline.rows {
    existing[row.input.id] = row
  }
  for row in probes.rows {
    let id = row.input.id
    if existing.get(id) is Some(original) {
      guard row.input == original.input &&
        row.observation == original.observation else {
        raise invalid(
          "case " + id,
          "conflicting baseline and probe; use distinct IDs or recapture with the same parser",
        )
      }
    }
  }
  // Both reports use the same canonical target order.
  let gaps = []
  for i, goal in before.goals {
    if goal.witnesses.is_empty() {
      gaps.push(pool.goals[i])
    }
  }
  let keep = choose_probes(probes.rows, gaps)
  let rows = baseline.rows.copy()
  let added = []
  let skipped = []
  for row in probes.rows {
    let id = row.input.id
    if keep.contains(id) {
      rows.push(row)
      added.push(id)
    } else {
      skipped.push(id)
    }
  }
  rows.sort_by_key(row => row.input.id)
  let projected = analyze_coverage({ rows, }, targets)
  let suite = validate_cases(rows.map(row => row.input))
  { suite, added, skipped, before, projected, }
}
