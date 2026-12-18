///|
priv struct SuiteBuilder {
  limit : Int32
  cases : Array[@drift.Case]
  seen : Map[String, Unit]
}

///|
/// JSON arrays distinguish empty tokens, punctuation and embedded spaces.
fn SuiteBuilder::emit(
  self : SuiteBuilder,
  command : Runnable,
  fields : Array[String],
  options : Array[String],
  positional : Array[String],
) -> Unit raise @drift.AuditError {
  let argv = [..command.route, ..options, ..positional]
  let key = @json.to_json(argv).stringify()
  if self.seen.contains(key) {
    return
  }
  guard self.cases.length() < self.limit else {
    raise @drift.AuditError::Invalid(
      at="boundary cases",
      reason="more than \{self.limit} unique probes; raise the case limit",
    )
  }
  self.seen[key] = ()
  self.cases.push({ id: "boundary/" + key, argv, fields: fields.copy(), })
}

///|
fn option_sample(option : @cli.OptionDef, spelling : String) -> Array[String] {
  match option.kind {
    BoolOpt => [spelling]
    StringOpt(_) => [spelling, "sample"]
    IntOpt(_) => [spelling, "1"]
  }
}

///|
fn option_seed(
  command : Runnable,
  include_optional~ : Bool,
  omit? : String,
) -> Array[String] {
  let tokens = []
  for option in command.options {
    if omit != Some(option.name) && (include_optional || option.required) {
      tokens.append(option_sample(option, "--" + option.name))
    }
  }
  tokens
}

///|
/// Include both attached and split spellings, plus rejected probes. The
/// parser decides whether repetitions, missing arguments and signs are valid.
fn option_variants(option : @cli.OptionDef) -> Array[Array[String]] {
  let flag = "--" + option.name
  let sample = option_sample(option, flag)
  let variants = [sample, [..sample, ..sample]]
  if option.short is Some(short) {
    let short_flag = "-" + short.to_string()
    variants.push(option_sample(option, short_flag))
    variants.push([..option_sample(option, short_flag), ..sample])
  }
  match option.kind {
    BoolOpt => variants.push([flag + "=false"])
    StringOpt(_) => {
      variants.push([flag])
      variants.push([flag, ""])
      variants.push([flag + "="])
      variants.push([flag, "space and 資料"])
      variants.push([flag + "=--literal"])
      variants.push([flag, "first", flag, "second"])
    }
    IntOpt(_) => {
      variants.push([flag])
      variants.push([flag + "="])
      for
        value in [
          "-2147483649", "-2147483648", "-2147483647", "-1", "0", "1", "2147483646",
          "2147483647", "2147483648", "1.5",
        ] {
        variants.push([flag + "=" + value])
      }
      variants.push([flag, "-2147483648"])
      variants.push([flag, "1", flag, "2"])
    }
  }
  variants
}

///|
fn positional_seed(
  command : Runnable,
  include_optional~ : Bool,
) -> Array[String] {
  let tokens = []
  for item in command.positionals {
    if item.required || include_optional {
      tokens.push("item-" + item.name)
    }
  }
  tokens
}

///|
fn SuiteBuilder::probe_route(
  self : SuiteBuilder,
  command : Runnable,
) -> Unit raise @drift.AuditError {
  let fields = command.fields()
  let required = option_seed(command, include_optional=false)
  let positional = positional_seed(command, include_optional=false)
  let all = positional_seed(command, include_optional=true)
  self.emit(command, fields, required, positional)
  self.emit(command, fields, option_seed(command, include_optional=true), all)
  self.emit(command, fields, required, ["--", ..positional])
  self.emit(command, fields, required, ["--", ..all, "--literal"])
  for option in command.options {
    let seed = option_seed(command, include_optional=false, omit=option.name)
    if option.required {
      self.emit(command, fields, seed, positional)
    }
    for variant in option_variants(option) {
      self.emit(command, fields, [..seed, ..variant], positional)
    }
  }
  for index, item in command.positionals {
    // Positionals must keep their declaration order. Exercise the prefix
    // ending just before this slot and preserve later slots for value probes.
    self.emit(command, fields, required, all[:index].to_owned())
    for literal in ["", "two words", "資料", "--literal"] {
      let values = all.copy()
      values[index] = literal
      self.emit(command, fields, required, ["--", ..values])
    }
    if item.multiple {
      self.emit(command, fields, required, ["--", ..all, "two", "three"])
    }
  }
}

///|
/// Derive a frozen case suite from the baseline cmder declarations.
/// Generate once and reuse these exact invocations across parser versions.
pub fn boundary_cases(
  app : @cli.CliApp,
  limit~ : Int32 = 1000,
) -> Array[@drift.Case] raise @drift.AuditError {
  guard limit > 0 else {
    raise @drift.AuditError::Invalid(
      at="boundary cases",
      reason="expected a positive limit",
    )
  }
  let builder : SuiteBuilder = { limit, cases: [], seen: Map([]), }
  for command in runnable_routes(app) {
    command.options.sort_by_key(option => option.name)
    builder.probe_route(command)
  }
  builder.cases.sort_by_key(input => input.id)
  builder.cases
}
