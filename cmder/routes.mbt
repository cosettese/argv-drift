///|
priv struct Runnable {
  route : Array[String]
  options : Array[@cli.OptionDef]
  positionals : Array[@cli.PositionalDef]
}

///|
/// Keep ancestor-local options out of the leaf observation schema.
fn runnable_routes(
  app : @cli.CliApp,
) -> Array[Runnable] raise @drift.AuditError {
  let routes : Array[Runnable] = []
  fn visit(
    command : @cli.CommandDef,
    route : Array[String],
    inherited : Array[@cli.OptionDef],
  ) -> Unit raise @drift.AuditError {
    let options = inherited.copy()
    let globals = inherited.copy()
    let names : Map[String, Unit] = Map([])
    for item in inherited {
      names[item.name] = ()
    }
    for item in command.options {
      guard !names.contains(item.name) else {
        raise @drift.AuditError::Invalid(
          at="cmder route " + route.join("/"),
          reason="ambiguous inherited option " + item.name,
        )
      }
      names[item.name] = ()
      options.push(item)
      if item.global {
        globals.push(item)
      }
    }
    if command.run is Some(_) {
      routes.push({
        route,
        options,
        positionals: command.positionals[:].to_owned(),
      })
    }
    for child in command.subcommands {
      visit(child, [..route, child.name], globals)
    }
  }
  visit(app.root, [], [])
  guard !routes.is_empty() else {
    raise @drift.AuditError::Invalid(at="cmder", reason="no runnable commands")
  }
  routes
}

///|
fn Runnable::fields(self : Runnable) -> Array[String] {
  let fields = self.options.map(option => option.name)
  for item in self.positionals {
    fields.push(item.name)
  }
  fields.sort()
  fields
}

///|
/// Derive requirements from runnable routes, visible declarations and defaults.
pub fn coverage_targets(
  app : @cli.CliApp,
  pairwise~ : Bool = false,
) -> Array[@drift.CoverageTarget] raise @drift.AuditError {
  let targets : Array[@drift.CoverageTarget] = []
  for command in runnable_routes(app) {
    let fields = command.fields()
    let defaults = []
    for option in command.options {
      match option.kind {
        IntOpt(Some(_)) | StringOpt(Some(_)) => defaults.push(option.name)
        _ => ()
      }
    }
    let together = []
    if pairwise {
      for index, name in fields {
        for other in fields[index + 1:] {
          together.push([name, other])
        }
      }
    }
    targets.push({ route: command.route, fields, defaults, together, })
  }
  targets
}
