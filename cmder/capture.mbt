///|
priv enum Field {
  Option(@cli.OptionKind)
  Positional
}

///|
fn visible_fields(
  app : @cli.CliApp,
  invocation : @cli.Invocation,
) -> Map[String, Field] raise @drift.AuditError {
  let fields : Map[String, Field] = Map([])
  let mut selected = app.root
  for segment in invocation.command_path {
    for option in selected.options {
      if option.global {
        fields[option.name] = Option(option.kind)
      }
    }
    guard selected.subcommands[:]
      .iter()
      .find_first(command => command.name == segment)
      is Some(child) else {
      raise @drift.AuditError::Invalid(
        at="cmder route",
        reason="unknown segment " + segment,
      )
    }
    selected = child
  }
  for option in selected.options {
    fields[option.name] = Option(option.kind)
  }
  for positional in selected.positionals {
    fields[positional.name] = Positional
  }
  fields
}

///|
fn observe_binding(
  invocation : @cli.Invocation,
  fields : Map[String, Field],
  name : String,
) -> @drift.Binding raise @cli.CliError {
  let context = invocation.context
  let value : @drift.BindingValue = match fields.get(name) {
    None => Undeclared
    Some(Option(StringOpt(_))) => Text(context.get_string_checked(name))
    Some(Option(IntOpt(_))) => Integer(context.get_int(name))
    Some(Option(BoolOpt)) => Flag(context.get_bool_checked(name))
    Some(Positional) => Positionals(context.get_strings_checked(name))
  }
  let source : @drift.Source? = match invocation.source_of(name) {
    Some(Argv) => Some(Argv)
    Some(Default) => Some(Default)
    Some(Env) => Some(Environment)
    Some(Override) => Some(Override)
    None => None
  }
  { name, value, source, }
}

///|
fn rejection_code(error : @cli.CliError) -> String {
  match error {
    ParseError(_) => "parse_error"
    InvalidDefinition(_) => "invalid_definition"
    UnknownArgument(_) => "unknown_argument"
    ArgumentTypeMismatch(..) => "argument_type_mismatch"
    UnexpectedLocalArgument(..) => "unexpected_local_argument"
    InvalidOverride(_, _) => "invalid_override"
    MissingCommand => "missing_command"
    UnknownCommand(_) => "unknown_command"
    MissingSubcommand(_, _) => "missing_subcommand"
    MissingHandler(_) => "missing_handler"
    MissingOption(_) => "missing_option"
    MissingPositional(_) => "missing_positional"
    InvalidInteger(_, _) => "invalid_integer"
    IntegerOutOfRange(_, _) => "integer_out_of_range"
  }
}

///|
/// Capture cmder's actual parse results. The app's handlers never run.
pub fn capture(
  app : @cli.CliApp,
  cases : Array[@drift.Case],
) -> @drift.Snapshot raise {
  @drift.capture(cases, (argv, observed) => observe(app, argv, observed))
}

///|
/// Verify repeated parses before returning a snapshot.
pub fn capture_stable(
  app : @cli.CliApp,
  cases : Array[@drift.Case],
  passes~ : Int32 = 2,
) -> @drift.Snapshot raise {
  @drift.capture_stable(
    cases,
    (argv, fields) => observe(app, argv, fields),
    passes~,
  )
}

///|
/// Verify token replacements against the candidate application's parser.
pub fn audit_migrations(
  app : @cli.CliApp,
  baseline : @drift.Snapshot,
  rules : Array[@drift.MigrationRule],
) -> Array[@drift.Migration] raise {
  @drift.audit_migrations(baseline, rules, (argv, observed) => {
    observe(app, argv, observed)
  })
}

///|
/// Reduce a finding using parse-only replays of both applications.
pub fn minimize_regression(
  baseline : @cli.CliApp,
  candidate : @cli.CliApp,
  input : @drift.Case,
  target : @drift.Finding,
  budget~ : Int32 = 256,
) -> @drift.Reduction raise {
  @drift.minimize_regression(
    input,
    target,
    (argv, fields) => observe(baseline, argv, fields),
    (argv, fields) => observe(candidate, argv, fields),
    budget~,
  )
}

///|
fn observe(
  app : @cli.CliApp,
  argv : ArrayView[String],
  observed : ArrayView[String],
) -> @drift.Observation raise {
  match app.parse(argv~) {
    Parsed(invocation) => {
      let fields = visible_fields(app, invocation)
      let bindings = []
      for name in observed {
        bindings.push(observe_binding(invocation, fields, name))
      }
      @drift.Observation::Parsed(
        route=invocation.command_path[:].to_owned(),
        bindings~,
      )
    }
    Help(_) => @drift.Observation::Help
    Version(_) => @drift.Observation::Version
    Failed(error) =>
      @drift.Observation::Rejected(
        code=rejection_code(error),
        message=error.message(),
      )
  }
}
