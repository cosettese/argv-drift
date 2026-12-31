///|
/// Each route requires one successful parse, each field an explicit argv
/// binding, and each combination all of its members in the same parse.
pub(all) struct CoverageTarget {
  route : Array[String]
  fields : Array[String]
  defaults : Array[String]
  together : Array[Array[String]]
}

///|
#derive(Eq, Debug)
pub(all) enum CoverageKind {
  Command
  ExplicitField
  DefaultUsed
  Combination
}

///|
pub struct CoverageGoal {
  route : Array[String]
  kind : CoverageKind
  fields : Array[String]
  witnesses : Array[String]
}

///|
pub struct CoverageReport {
  checked_cases : Int32
  non_parsed : Array[String]
  outside_routes : Array[String]
  goals : Array[CoverageGoal]
}

///|
pub fn CoverageReport::missing(self : CoverageReport) -> Array[CoverageGoal] {
  self.goals.filter(goal => goal.witnesses.is_empty())
}

///|
fn CoverageGoal::to_json(self : CoverageGoal) -> Json {
  let name = match self.kind {
    Command => "command"
    ExplicitField => "explicit"
    DefaultUsed => "default"
    Combination => "combination"
  }
  {
    "route": @json.to_json(self.route),
    "kind": Json::string(name),
    "fields": @json.to_json(self.fields),
    "witnesses": @json.to_json(self.witnesses),
  }
}

///|
pub fn CoverageReport::to_json(self : CoverageReport) -> Json {
  let missing = self.missing().length()
  {
    "checked_cases": @json.to_json(self.checked_cases),
    "non_parsed": @json.to_json(self.non_parsed),
    "outside_routes": @json.to_json(self.outside_routes),
    "total": @json.to_json(self.goals.length()),
    "covered": @json.to_json(self.goals.length() - missing),
    "goals": Json::array(self.goals.map(goal => goal.to_json())),
  }
}

///|
fn route_key(route : Array[String]) -> String {
  @json.to_json(route).stringify()
}

///|
fn coverage_goals(
  target : CoverageTarget,
  path : String,
) -> Array[CoverageGoal] raise AuditError {
  let route = target.route.copy()
  guard !route.contains("") else {
    raise invalid(path + "/route", "empty route segment")
  }
  let fields = sorted_names(target.fields, path + "/fields")
  let names : Map[String, Unit] = Map([])
  let goals : Array[CoverageGoal] = [
    { route: route.copy(), kind: Command, fields: [], witnesses: [], },
  ]
  for field in fields {
    names[field] = ()
    goals.push({
      route: route.copy(),
      kind: ExplicitField,
      fields: [field],
      witnesses: [],
    })
  }
  for field in sorted_names(target.defaults, path + "/defaults") {
    guard names.contains(field) else {
      raise invalid(path + "/defaults", "unknown field " + field)
    }
    goals.push({
      route: route.copy(),
      kind: DefaultUsed,
      fields: [field],
      witnesses: [],
    })
  }
  let groups : Map[String, Array[String]] = Map([])
  for index, combination in target.together {
    let at = "\{path}/together/\{index}"
    let members = sorted_names(combination, at)
    guard members.length() >= 2 else {
      raise invalid(at, "expected two or more fields")
    }
    for field in members {
      guard names.contains(field) else {
        raise invalid(at, "unknown field " + field)
      }
    }
    let key = route_key(members)
    guard !groups.contains(key) else {
      raise invalid(at, "duplicate field combination")
    }
    groups[key] = members
  }
  let keys = groups.keys().to_array()
  keys.sort()
  for key in keys {
    goals.push({
      route: route.copy(),
      kind: Combination,
      fields: groups[key],
      witnesses: [],
    })
  }
  goals
}

///|
fn index_coverage(
  targets : Array[CoverageTarget],
) -> Map[String, Array[CoverageGoal]] raise AuditError {
  guard !targets.is_empty() else {
    raise invalid("routes", "at least one route is required")
  }
  let by_route : Map[String, Array[CoverageGoal]] = Map([])
  for index, target in targets {
    let key = route_key(target.route)
    let path = "routes/\{index}"
    guard !by_route.contains(key) else {
      raise invalid(path + "/route", "duplicate route " + key)
    }
    by_route[key] = coverage_goals(target, path)
  }
  by_route
}

///|
/// Count observed sources. Rejections and out-of-scope routes stay visible.
pub fn analyze_coverage(
  snapshot : Snapshot,
  targets : Array[CoverageTarget],
) -> CoverageReport raise AuditError {
  let by_route = index_coverage(targets)
  let non_parsed = []
  let outside_routes = []
  for row in snapshot.rows {
    let id = row.input.id
    guard row.observation is Parsed(route~, bindings~) else {
      non_parsed.push(id)
      continue
    }
    guard by_route.get(route_key(route)) is Some(goals) else {
      outside_routes.push(id)
      continue
    }
    let sources : Map[String, Source] = Map([])
    for binding in bindings {
      if binding.source is Some(source) {
        sources[binding.name] = source
      }
    }
    for goal in goals {
      let covered = match goal.kind {
        Command => true
        DefaultUsed => sources.get(goal.fields[0]) == Some(Default)
        ExplicitField | Combination =>
          goal.fields.iter().all(name => sources.get(name) == Some(Argv))
      }
      if covered {
        goal.witnesses.push(id)
      }
    }
  }
  let keys = by_route.keys().to_array()
  keys.sort()
  let goals = []
  for key in keys {
    goals.append(by_route[key])
  }
  { checked_cases: snapshot.rows.length(), non_parsed, outside_routes, goals, }
}

///|
/// Decode and validate the same route requirements accepted by the library.
pub fn coverage_targets_from_json(
  text : StringView,
) -> Array[CoverageTarget] raise AuditError {
  let root = as_object(read_json(text), "$")
  verify_keys(root, ["routes"], "$")
  let targets : Array[CoverageTarget] = []
  for index, item in as_array(root["routes"], "$/routes") {
    let at = "$/routes/\{index}"
    let row = as_object(item, at)
    verify_keys(row, ["route", "fields", "defaults", "together"], at)
    let together = []
    for i, group in as_array(row["together"], at + "/together") {
      together.push(text_array(group, "\{at}/together/\{i}"))
    }
    let target : CoverageTarget = {
      route: text_array(row["route"], at + "/route"),
      fields: text_array(row["fields"], at + "/fields"),
      defaults: text_array(row["defaults"], at + "/defaults"),
      together,
    }
    targets.push(target)
  }
  ignore(index_coverage(targets))
  targets
}
