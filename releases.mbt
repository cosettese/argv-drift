///|
/// Named evidence for a release still supported by the caller.
pub(all) struct ReleaseBaseline {
  release : String
  snapshot : Snapshot
}

///|
pub struct ReleaseReview {
  release : String
  report : Report
}

///|
pub struct ReleaseMatrix {
  reviews : Array[ReleaseReview]
}

///|
pub fn ReleaseMatrix::compatible(self : ReleaseMatrix) -> Bool {
  self.reviews.iter().all(entry => entry.report.compatible())
}

///|
pub fn ReleaseMatrix::to_json(self : ReleaseMatrix) -> Json {
  {
    "compatible": Json::boolean(self.compatible()),
    "releases": Json::array(
      self.reviews.map(entry => {
        "release": Json::string(entry.release),
        "report": entry.report.to_json(),
      }),
    ),
  }
}

///|
fn ordered_baselines(
  baselines : Array[ReleaseBaseline],
) -> Array[ReleaseBaseline] raise AuditError {
  guard !baselines.is_empty() else {
    raise invalid("releases", "supply at least one supported release")
  }
  let labels = sorted_names(baselines.map(entry => entry.release), "releases")
  let by_release : Map[String, Snapshot] = Map([])
  for entry in baselines {
    by_release[entry.release] = entry.snapshot
  }
  labels.map(release => { release, snapshot: by_release[release], })
}

///|
fn review_baseline(
  entry : ReleaseBaseline,
  candidate : Snapshot,
) -> ReleaseReview raise AuditError {
  let report = compare(entry.snapshot, candidate) catch {
    error =>
      raise invalid(
        "release " + Json::string(entry.release).stringify(),
        "\{error}",
      )
  }
  { release: entry.release, report, }
}

///|
/// Compare a candidate with every supported release. Unusable evidence is
/// reported with its release label; comparable regressions are all retained.
pub fn compare_releases(
  baselines : Array[ReleaseBaseline],
  candidate : Snapshot,
) -> ReleaseMatrix raise AuditError {
  let reviews = []
  for entry in ordered_baselines(baselines) {
    reviews.push(review_baseline(entry, candidate))
  }
  { reviews, }
}
