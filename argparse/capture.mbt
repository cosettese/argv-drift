///|
/// The shape of a declared argument at the selected parser route.
#derive(Eq, Debug)
pub(all) enum FieldKind {
  Scalar
  RepeatedOption
  Positional
  Boolean
  Counter
}

///|
/// The observed declarations available on a route, including inherited
/// globals. Use an empty route for the root. Leave a removed field out.
pub(all) struct RouteFields {
  route : Array[String]
  fields : Map[String, FieldKind]
}

///|
fn reject(at : String, reason : String) -> @drift.AuditError {
  Invalid(at~, reason~)
}

///|
fn validate_routes(routes : Array[RouteFields]) -> Unit raise @drift.AuditError {
  let previous : Array[Array[String]] = []
  for item in routes {
    let at = "argparse route " + item.route.join("/")
    guard !item.route.contains("") else {
      raise reject(at, "empty route segment")
    }
    guard !previous.contains(item.route) else {
      raise reject(at, "duplicate route")
    }
    previous.push(item.route)
    guard !item.fields.contains("") else {
      raise reject(at, "empty field name")
    }
  }
}

///|
fn source_for(matches : @parser.Matches, name : String) -> @drift.Source? {
  match matches.sources.get(name) {
    Some(Argv) => Some(Argv)
    Some(Default) => Some(Default)
    Some(Env) => Some(Environment)
    None => None
  }
}

///|
fn binding(
  route : Array[String],
  matches : @parser.Matches,
  ancestors : Array[@parser.Matches],
  declared : FieldKind?,
  name : String,
) -> @drift.Binding raise @drift.AuditError {
  let at = "argparse route /\{route.join("/")}/\{name}"
  let source = source_for(matches, name)
  let flag = matches.flags.get(name)
  let count = matches.flag_counts.get(name)
  let values = matches.values.get(name)
  if declared is Some(Scalar | RepeatedOption | Positional) {
    guard flag is None && count is None else {
      raise reject(at, "expected a value argument")
    }
  }
  let value : @drift.BindingValue = match declared {
    None => {
      guard source is None && flag is None && count is None && values is None else {
        raise reject(
          at, "parsed field has no declaration in the observation schema",
        )
      }
      guard !ancestors.iter().any(parent => parent.sources.contains(name)) else {
        raise reject(at, "observed field belongs to an ancestor command")
      }
      Undeclared
    }
    Some(Boolean) => {
      guard values is None && count is None else {
        raise reject(at, "expected a Boolean flag")
      }
      Flag(flag.unwrap_or(false))
    }
    Some(Counter) => {
      guard values is None else { raise reject(at, "expected a counting flag") }
      match (count, flag) {
        (Some(value), _) => Integer(Some(value))
        (None, None) => Integer(None)
        (None, Some(false)) => Integer(Some(0))
        (None, Some(true)) =>
          raise reject(at, "Boolean flag cannot be observed as a counter")
      }
    }
    Some(Scalar) => {
      let values = values.unwrap_or([])
      guard values.length() <= 1 else {
        raise reject(at, "multiple values require RepeatedOption or Positional")
      }
      Text(values.get(0))
    }
    Some(RepeatedOption) => OptionValues(values.unwrap_or([]))
    Some(Positional) => Positionals(values.unwrap_or([]))
  }
  { name, value, source, }
}

///|
fn observe(
  command : @parser.Command,
  routes : Array[RouteFields],
  env : Map[String, String],
  argv : ArrayView[String],
  observed : ArrayView[String],
) -> @drift.Observation raise @drift.AuditError {
  match command.parse_outcome(argv~, env~) {
    Help(_) => Help
    Version(_) => Version
    Failed(error) => Rejected(code="parse_error", message=error.to_string())
    Parsed(root) => {
      let route = []
      let ancestors = []
      let leaf = for current = root {
        match current.subcommand {
          None => break current
          Some((segment, child)) => {
            route.push(segment)
            ancestors.push(current)
            continue child
          }
        }
      }
      if observed.is_empty() {
        return Parsed(route~, bindings=[])
      }
      guard routes.iter().find_first(item => item.route == route)
        is Some(schema) else {
        raise reject(
          "argparse route /\{route.join("/")}",
          "missing observation schema",
        )
      }
      let bindings = []
      for name in observed {
        bindings.push(
          binding(route, leaf, ancestors, schema.fields.get(name), name),
        )
      }
      Parsed(route~, bindings~)
    }
  }
}

///|
/// Capture actual standard-library parses with explicit environment input.
pub fn capture(
  command : @parser.Command,
  cases : Array[@drift.Case],
  routes : Array[RouteFields],
  env~ : Map[String, String] = Map([]),
) -> @drift.Snapshot raise {
  validate_routes(routes)
  @drift.capture(cases, (argv, observed) => {
    observe(command, routes, env, argv, observed)
  })
}

///|
/// Verify repeated parses against the same explicit environment input.
pub fn capture_stable(
  command : @parser.Command,
  cases : Array[@drift.Case],
  routes : Array[RouteFields],
  env~ : Map[String, String] = Map([]),
  passes~ : Int32 = 2,
) -> @drift.Snapshot raise {
  validate_routes(routes)
  @drift.capture_stable(
    cases,
    (argv, observed) => observe(command, routes, env, argv, observed),
    passes~,
  )
}

///|
/// Verify token replacements with a standard-library candidate command.
pub fn audit_migrations(
  command : @parser.Command,
  baseline : @drift.Snapshot,
  rules : Array[@drift.MigrationRule],
  routes : Array[RouteFields],
  env~ : Map[String, String] = Map([]),
) -> Array[@drift.Migration] raise {
  validate_routes(routes)
  @drift.audit_migrations(baseline, rules, (argv, observed) => {
    observe(command, routes, env, argv, observed)
  })
}
