///|
/// One candidate suite covering all retained baselines.
pub struct ReleasePlan {
  priv baselines : Array[ReleaseBaseline]
  priv suite : Array[Case]
}

///|
/// Collect required cases, combining observed field names when several
/// releases record the same literal invocation. A reused ID with different
/// argv is ambiguous and requires distinct IDs in the baseline suites.
pub fn plan_releases(
  baselines : Array[ReleaseBaseline],
) -> ReleasePlan raise AuditError {
  let baselines = ordered_baselines(baselines)
  let calls : Map[String, Case] = Map([])
  for entry in baselines {
    for row in entry.snapshot.rows {
      let input = row.input
      match calls.get(input.id) {
        None => calls[input.id] = input
        Some(existing) => {
          guard input.argv == existing.argv else {
            raise invalid(
              "case \{input.id}/argv",
              "release \{entry.release} reuses this ID for different argv",
            )
          }
          let fields : Map[String, Unit] = Map([])
          for field in existing.fields {
            fields[field] = ()
          }
          for field in input.fields {
            fields[field] = ()
          }
          let combined = fields.keys().to_array()
          combined.sort()
          calls[input.id] = { ..existing, fields: combined, }
        }
      }
    }
  }
  let suite = calls.values().to_array()
  suite.sort_by_key(input => input.id)
  { baselines, suite, }
}

///|
/// Export the required capture suite in canonical order.
pub fn ReleasePlan::cases_json(self : ReleasePlan) -> Json {
  {
    "cases": Json::array(
      self.suite.map(input => {
        "id": Json::string(input.id),
        "argv": @json.to_json(input.argv),
        "fields": @json.to_json(input.fields),
      }),
    ),
  }
}

///|
fn project_release(
  baseline : Snapshot,
  captured : Map[String, Row],
) -> Snapshot {
  let rows = baseline.rows.map(old => {
    let input = old.input
    let next = captured[input.id].observation
    let observation = match next {
      Parsed(route~, bindings~) => {
        let by_name : Map[String, Binding] = Map([])
        for binding in bindings {
          by_name[binding.name] = binding
        }
        Parsed(route~, bindings=input.fields.map(field => by_name[field]))
      }
      _ => next
    }
    { input, observation, }
  })
  { rows, }
}

///|
/// Require all cases and observed fields in the plan, then compare each
/// baseline with the portion of the same candidate snapshot it requested.
pub fn ReleasePlan::verify(
  self : ReleasePlan,
  candidate : Snapshot,
) -> ReleaseMatrix raise AuditError {
  let captured : Map[String, Row] = Map([])
  for row in candidate.rows {
    captured[row.input.id] = row
  }
  for input in self.suite {
    guard captured.get(input.id) is Some(actual) else {
      raise invalid(
        "candidate cases",
        "missing planned case " + Json::string(input.id).stringify(),
      )
    }
    guard input.argv == actual.input.argv else {
      raise invalid(
        "case \{input.id}/argv",
        "candidate differs from the planned invocation",
      )
    }
    guard input.fields == actual.input.fields else {
      raise invalid(
        "case \{input.id}/fields",
        "candidate differs from the planned field set",
      )
    }
  }
  guard candidate.rows.length() == self.suite.length() else {
    raise invalid(
      "candidate cases", "candidate contains cases outside the plan",
    )
  }
  let reviews = []
  for entry in self.baselines {
    reviews.push(
      review_baseline(entry, project_release(entry.snapshot, captured)),
    )
  }
  { reviews, }
}
