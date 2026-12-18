///|
fn source_json(source : Source?) -> Json {
  match source {
    None => Json::null()
    Some(Argv) => Json::string("argv")
    Some(Default) => Json::string("default")
    Some(Environment) => Json::string("environment")
    Some(Override) => Json::string("override")
  }
}

///|
fn binding_json(binding : Binding) -> Json {
  let (kind, value) = match binding.value {
    Undeclared => ("undeclared", Json::null())
    Text(None) => ("text", Json::null())
    Text(Some(value)) => ("text", Json::string(value))
    Integer(None) => ("integer", Json::null())
    Integer(Some(value)) => ("integer", @json.to_json(value))
    Flag(value) => ("flag", Json::boolean(value))
    OptionValues(values) => ("option_values", @json.to_json(values))
    Positionals(values) => ("positionals", @json.to_json(values))
  }
  {
    "name": Json::string(binding.name),
    "kind": Json::string(kind),
    "value": value,
    "source": source_json(binding.source),
  }
}

///|
fn observation_json(observation : Observation) -> Json {
  match observation {
    Parsed(route~, bindings~) =>
      {
        "outcome": Json::string("parsed"),
        "route": @json.to_json(route),
        "bindings": Json::array(bindings.map(binding_json)),
      }
    Rejected(code~, message~) =>
      {
        "outcome": Json::string("rejected"),
        "code": Json::string(code),
        "message": Json::string(message),
      }
    Help => { "outcome": Json::string("help") }
    Version => { "outcome": Json::string("version") }
  }
}

///|
/// Serialize evidence in canonical case and field order.
pub fn Snapshot::to_json(self : Snapshot) -> Json {
  let rows : Array[Json] = self.rows.map(row => {
    "id": Json::string(row.input.id),
    "argv": @json.to_json(row.input.argv),
    "fields": @json.to_json(row.input.fields),
    "observation": observation_json(row.observation),
  })
  {
    "format": Json::string("argv-drift/snapshot-v1"),
    "cases": Json::array(rows),
  }
}

///|
fn read_json(text : StringView) -> Json raise AuditError {
  @json.parse(text, reject_duplicate_keys=true, preserve_number_repr=true) catch {
    error => raise invalid("$", error.to_string())
  }
}

///|
fn as_object(value : Json, at : String) -> Map[String, Json] raise AuditError {
  guard value is Object(fields) else { raise invalid(at, "expected an object") }
  fields
}

///|
fn verify_keys(
  fields : Map[String, Json],
  keys : ArrayView[String],
  at : String,
) -> Unit raise AuditError {
  for key, _ in fields {
    guard keys.contains(key) else {
      raise invalid(at, "unsupported field " + Json::string(key).stringify())
    }
  }
  for key in keys {
    guard fields.contains(key) else {
      raise invalid(at + "/" + key, "missing field")
    }
  }
}

///|
fn required(
  fields : Map[String, Json],
  key : String,
  at : String,
) -> Json raise AuditError {
  guard fields.get(key) is Some(value) else {
    raise invalid(at + "/" + key, "missing field")
  }
  value
}

///|
fn as_text(value : Json, at : String) -> String raise AuditError {
  guard value is String(text) else { raise invalid(at, "expected a string") }
  text
}

///|
fn as_array(value : Json, at : String) -> Array[Json] raise AuditError {
  guard value is Array(items) else { raise invalid(at, "expected an array") }
  items
}

///|
fn text_array(value : Json, at : String) -> Array[String] raise AuditError {
  let items = as_array(value, at)
  let strings = []
  for index, item in items {
    strings.push(as_text(item, "\{at}/\{index}"))
  }
  strings
}

///|
fn read_case(fields : Map[String, Json], at : String) -> Case raise AuditError {
  {
    id: as_text(required(fields, "id", at), at + "/id"),
    argv: text_array(required(fields, "argv", at), at + "/argv"),
    fields: text_array(required(fields, "fields", at), at + "/fields"),
  }
}

///|
fn case_document(cases : Array[Case]) -> Json {
  {
    "cases": Json::array(
      cases.map(input => {
        "id": Json::string(input.id),
        "argv": @json.to_json(input.argv),
        "fields": @json.to_json(input.fields),
      }),
    ),
  }
}

///|
/// Validate and serialize a case suite in the same order used for capture.
pub fn cases_to_json(cases : Array[Case]) -> Json raise AuditError {
  case_document(validate_cases(cases))
}

///|
/// Read a reusable JSON case suite with strict validation.
pub fn cases_from_json(text : StringView) -> Array[Case] raise AuditError {
  let doc = as_object(read_json(text), "$")
  verify_keys(doc, ["cases"], "$")
  let rows = as_array(required(doc, "cases", "$"), "$/cases")
  let cases = []
  for index, row in rows {
    let at = "$/cases/\{index}"
    let fields = as_object(row, at)
    verify_keys(fields, ["id", "argv", "fields"], at)
    cases.push(read_case(fields, at))
  }
  validate_cases(cases)
}

///|
fn read_source(value : Json, at : String) -> Source? raise AuditError {
  match value {
    Null => None
    String("argv") => Some(Argv)
    String("default") => Some(Default)
    String("environment") => Some(Environment)
    String("override") => Some(Override)
    _ =>
      raise invalid(at, "expected argv, default, environment, override or null")
  }
}

///|
fn read_integer(value : Json, at : String) -> Int32? raise AuditError {
  match value {
    Null => None
    Number(_, repr=Some(text)) =>
      // Parse the original decimal spelling to avoid accepting rounded values.
      Some(@string.parse_int(text)) catch {
        _ => raise invalid(at, "expected an Int32 decimal integer or null")
      }
    _ => raise invalid(at, "expected an Int32 decimal integer or null")
  }
}

///|
fn read_binding(value : Json, at : String) -> Binding raise AuditError {
  let fields = as_object(value, at)
  verify_keys(fields, ["name", "kind", "value", "source"], at)
  let kind = as_text(required(fields, "kind", at), at + "/kind")
  let value = required(fields, "value", at)
  let payload = at + "/value"
  let value = match (kind, value) {
    ("undeclared", Null) => Undeclared
    ("undeclared", _) =>
      raise invalid(payload, "undeclared fields require null")
    ("text", Null) => Text(None)
    ("text", value) => Text(Some(as_text(value, payload)))
    ("integer", value) => Integer(read_integer(value, payload))
    ("flag", True) => Flag(true)
    ("flag", False) => Flag(false)
    ("flag", _) => raise invalid(payload, "expected a Boolean")
    ("option_values", value) => OptionValues(text_array(value, payload))
    ("positionals", value) => Positionals(text_array(value, payload))
    _ =>
      raise invalid(
        at + "/kind",
        "unsupported binding kind " + Json::string(kind).stringify(),
      )
  }
  {
    name: as_text(required(fields, "name", at), at + "/name"),
    value,
    source: read_source(required(fields, "source", at), at + "/source"),
  }
}

///|
fn read_observation(value : Json, at : String) -> Observation raise AuditError {
  let fields = as_object(value, at)
  match as_text(required(fields, "outcome", at), at + "/outcome") {
    "parsed" => {
      verify_keys(fields, ["outcome", "route", "bindings"], at)
      let route = text_array(required(fields, "route", at), at + "/route")
      let items = as_array(required(fields, "bindings", at), at + "/bindings")
      let bindings = []
      for index, item in items {
        bindings.push(read_binding(item, "\{at}/bindings/\{index}"))
      }
      Parsed(route~, bindings~)
    }
    "rejected" => {
      verify_keys(fields, ["outcome", "code", "message"], at)
      Rejected(
        code=as_text(required(fields, "code", at), at + "/code"),
        message=as_text(required(fields, "message", at), at + "/message"),
      )
    }
    "help" => {
      verify_keys(fields, ["outcome"], at)
      Help
    }
    "version" => {
      verify_keys(fields, ["outcome"], at)
      Version
    }
    outcome =>
      raise invalid(
        at + "/outcome",
        "unsupported outcome " + Json::string(outcome).stringify(),
      )
  }
}

///|
/// Read version 1 evidence. Unknown fields, duplicate keys and incomplete rows
/// are rejected with a location.
pub fn Snapshot::from_json(text : StringView) -> Snapshot raise AuditError {
  read_snapshot(read_json(text))
}

///|
fn read_snapshot(value : Json) -> Snapshot raise AuditError {
  let doc = as_object(value, "$")
  verify_keys(doc, ["format", "cases"], "$")
  guard required(doc, "format", "$") is String("argv-drift/snapshot-v1") else {
    raise invalid("$/format", "expected argv-drift/snapshot-v1")
  }
  let rows = []
  let ids : Map[String, Unit] = Map([])
  let cases = as_array(required(doc, "cases", "$"), "$/cases")
  guard !cases.is_empty() else {
    raise invalid("$/cases", "at least one case is required")
  }
  for index, entry in cases {
    let at = "$/cases/\{index}"
    let row = as_object(entry, at)
    verify_keys(row, ["id", "argv", "fields", "observation"], at)
    let input = normalize_case(read_case(row, at))
    guard !ids.contains(input.id) else {
      raise invalid(
        at + "/id",
        "duplicate case ID " + Json::string(input.id).stringify(),
      )
    }
    ids[input.id] = ()
    let observation = read_observation(
      required(row, "observation", at),
      at + "/observation",
    )
    rows.push({ input, observation: validate_observation(input, observation), })
  }
  rows.sort_by_key(row => row.input.id)
  { rows, }
}
