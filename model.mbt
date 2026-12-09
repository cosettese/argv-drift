///|
/// A downstream call and the canonical parameter names to observe.
/// argv excludes the executable name and preserves each argument verbatim.
#derive(Eq, Debug)
pub(all) struct Case {
  id : String
  argv : Array[String]
  fields : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) enum Source {
  Argv
  Default
  Environment
  Override
}

///|
/// A field can be undeclared, declared without a value, or bound.
#derive(Eq, Debug)
pub(all) enum BindingValue {
  Undeclared
  Text(String?)
  Integer(Int32?)
  Flag(Bool)
  OptionValues(Array[String])
  Positionals(Array[String])
}

///|
#derive(Eq, Debug)
pub(all) struct Binding {
  name : String
  value : BindingValue
  source : Source?
}

///|
/// Only parsed invocations have a route and observed bindings.
/// Rejection text is retained for troubleshooting. Its code is compared.
#derive(Eq, Debug)
pub(all) enum Observation {
  Parsed(route~ : Array[String], bindings~ : Array[Binding])
  Rejected(code~ : String, message~ : String)
  Help
  Version
}

///|
#derive(Debug)
pub(all) suberror AuditError {
  Invalid(at~ : String, reason~ : String)
}

///|
pub impl Show for AuditError with fn output(self, logger) {
  let Invalid(at~, reason~) = self
  logger.write_string(at + ": " + reason)
}

///|
priv struct Row {
  input : Case
  observation : Observation
}

///|
/// Validated, sorted evidence from one CLI release.
pub struct Snapshot {
  priv rows : Array[Row]
}

///|
fn invalid(at : String, reason : String) -> AuditError {
  Invalid(at~, reason~)
}

///|
fn sorted_names(
  names : Array[String],
  at : String,
) -> Array[String] raise AuditError {
  let sorted = names.copy()
  sorted.sort()
  let mut previous = None
  for name in sorted {
    guard !name.is_empty() else { raise invalid(at, "empty name") }
    guard previous != Some(name) else {
      raise invalid(at, "duplicate name " + Json::string(name).stringify())
    }
    previous = Some(name)
  }
  sorted
}

///|
fn normalize_case(input : Case) -> Case raise AuditError {
  guard !input.id.is_empty() else { raise invalid("cases", "empty case ID") }
  for index, arg in input.argv {
    guard !arg.contains("\u0000") else {
      raise invalid(
        "case \{input.id}/argv/\{index}",
        "NUL cannot occur in argv",
      )
    }
  }
  {
    id: input.id,
    argv: input.argv.copy(),
    fields: sorted_names(input.fields, "case \{input.id}/fields"),
  }
}

///|
fn validate_cases(cases : Array[Case]) -> Array[Case] raise AuditError {
  guard !cases.is_empty() else {
    raise invalid("cases", "at least one case is required")
  }
  let sorted : Array[Case] = []
  let ids : Map[String, Unit] = Map([])
  for input in cases {
    let input = normalize_case(input)
    guard !ids.contains(input.id) else {
      raise invalid(
        "cases",
        "duplicate case ID " + Json::string(input.id).stringify(),
      )
    }
    ids[input.id] = ()
    sorted.push(input)
  }
  sorted.sort_by_key(input => input.id)
  sorted
}

///|
fn validate_observation(
  input : Case,
  observation : Observation,
) -> Observation raise AuditError {
  let at = "case \{input.id}/observation"
  match observation {
    Rejected(code~, ..) => {
      guard !code.is_empty() else { raise invalid(at, "empty rejection code") }
      observation
    }
    Help | Version => observation
    Parsed(route~, bindings~) => {
      guard !route.contains("") else {
        raise invalid(at, "empty route segment")
      }
      let sorted = bindings.copy()
      sorted.sort_by_key(binding => binding.name)
      guard sorted.map(binding => binding.name) == input.fields else {
        raise invalid(at, "bindings must cover exactly the declared fields")
      }
      let bindings = sorted.map(binding => {
        match binding.value {
          Positionals(values) =>
            { ..binding, value: Positionals(values.copy()), }
          OptionValues(values) =>
            { ..binding, value: OptionValues(values.copy()), }
          _ => binding
        }
      })
      for binding in bindings {
        let present = match binding.value {
          Undeclared | Text(None) | Integer(None) => false
          Positionals(values) | OptionValues(values) => !values.is_empty()
          Flag(true) | Text(Some(_)) | Integer(Some(_)) => true
          Flag(false) => binding.source is Some(_)
        }
        guard present == (binding.source is Some(_)) else {
          raise invalid(
            at + "/" + binding.name,
            "binding value and source disagree",
          )
        }
      }
      Parsed(route=route.copy(), bindings~)
    }
  }
}

///|
/// Capture a complete suite through a parser adapter without executing commands.
/// Invalid or incomplete evidence raises an error and produces no snapshot.
pub fn capture(
  cases : Array[Case],
  evaluate : (ArrayView[String], ArrayView[String]) -> Observation raise,
) -> Snapshot raise {
  capture_ordered(validate_cases(cases), evaluate)
}

///|
fn capture_ordered(
  cases : Array[Case],
  evaluate : (ArrayView[String], ArrayView[String]) -> Observation raise,
) -> Snapshot raise {
  let rows : Array[Row] = []
  for input in cases {
    let observation = evaluate(input.argv[:], input.fields[:])
    rows.push({ input, observation: validate_observation(input, observation), })
  }
  rows.sort_by_key(row => row.input.id)
  { rows, }
}

///|
/// Capture a suite only if its parser observations remain equivalent across
/// the requested passes. Alternate the input order to detect shared state.
/// Pass counts 2 through 16 are supported, including the initial capture.
pub fn capture_stable(
  cases : Array[Case],
  evaluate : (ArrayView[String], ArrayView[String]) -> Observation raise,
  passes~ : Int32 = 2,
) -> Snapshot raise {
  guard passes >= 2 && passes <= 16 else {
    raise invalid("capture passes", "expected between 2 and 16 passes")
  }
  let forward = validate_cases(cases)
  let reverse = forward.rev()
  let reference = capture_ordered(forward, evaluate)
  for index in 1..<passes {
    let order = if index % 2 == 0 { forward } else { reverse }
    let current = capture_ordered(order, evaluate)
    let report = compare(reference, current)
    guard report.compatible() else {
      let at = "capture pass \{index + 1}"
      raise invalid(
        at,
        "parser results changed: " + report.to_json().stringify(),
      )
    }
  }
  reference
}
