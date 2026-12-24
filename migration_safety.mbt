///|
#derive(Eq, Debug)
pub(all) enum MigrationHazard {
  MergedInputs
  ChainedRewrite
  LiteralTailChanged
  EmptyInvocation
}

///|
pub struct MigrationWarning {
  case_id : String
  hazard : MigrationHazard
  related : Array[String]
}

///|
pub fn MigrationWarning::to_json(self : MigrationWarning) -> Json {
  let hazard = match self.hazard {
    MergedInputs => "merged_inputs"
    ChainedRewrite => "chained_rewrite"
    LiteralTailChanged => "literal_tail_changed"
    EmptyInvocation => "empty_invocation"
  }
  {
    "case_id": Json::string(self.case_id),
    "hazard": Json::string(hazard),
    "related": @json.to_json(self.related),
  }
}

///|
fn literal_tail(argv : Array[String]) -> Array[String]? {
  for i, token in argv {
    if token == "--" {
      return Some(argv[i + 1:].to_owned())
    }
  }
  None
}

///|
fn index_invocation(
  index : Map[String, Array[String]],
  key : String,
  id : String,
) -> Unit {
  if index.get(key) is Some(ids) {
    ids.push(id)
  } else {
    index[key] = [id]
  }
}

///|
/// Inspect all proposed destinations, including unedited baseline commands.
/// A chain is flagged at every edge, so swaps and longer cycles cannot pass.
pub fn MigrationPlan::warnings(self : MigrationPlan) -> Array[MigrationWarning] {
  let origins : Map[String, String] = Map([])
  let edits : Map[String, String] = Map([])
  let sources : Map[String, Array[String]] = Map([])
  let destinations : Map[String, Array[String]] = Map([])
  for item in self.cases {
    let id = item.old.input.id
    edits[id] = @json.to_json(item.rewritten.argv).stringify()
    index_invocation(
      sources,
      @json.to_json(item.old.input.argv).stringify(),
      id,
    )
  }
  for row in self.baseline.rows {
    let id = row.input.id
    let key = @json.to_json(row.input.argv).stringify()
    origins[id] = key
    index_invocation(destinations, edits.get(id).unwrap_or(key), id)
  }
  let warnings : Array[MigrationWarning] = []
  for item in self.cases {
    let id = item.old.input.id
    let next = item.rewritten.argv
    let key = edits[id]
    if next.is_empty() {
      warnings.push({ case_id: id, hazard: EmptyInvocation, related: [], })
    }
    if literal_tail(item.old.input.argv) != literal_tail(next) {
      warnings.push({ case_id: id, hazard: LiteralTailChanged, related: [], })
    }
    let collisions = destinations[key].filter(other => {
      origins[other] != origins[id]
    })
    if !collisions.is_empty() {
      warnings.push({ case_id: id, hazard: MergedInputs, related: collisions, })
    }
    if sources.get(key) is Some(ids) {
      warnings.push({
        case_id: id,
        hazard: ChainedRewrite,
        related: ids.copy(),
      })
    }
  }
  warnings
}
