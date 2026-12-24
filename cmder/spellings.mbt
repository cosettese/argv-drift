///|
/// Test both forms in the baseline first, then retain the old short spelling
/// when replaying the new parser.
pub struct SpellingAudit {
  checks : Array[@drift.Migration]
}

///|
pub fn SpellingAudit::passes(self : SpellingAudit) -> Bool {
  self.checks.iter().all(item => item.verified())
}

///|
pub fn SpellingAudit::to_json(self : SpellingAudit) -> Json {
  {
    "passes": Json::boolean(self.passes()),
    "checked": @json.to_json(self.checks.length()),
    "checks": Json::array(self.checks.map(item => item.to_json())),
  }
}

///|
fn spelling_values(option : @cli.OptionDef) -> Array[Array[String]] {
  match option.kind {
    BoolOpt => [[]]
    StringOpt(_) => [[""], ["sample"], ["two words"], ["資料"], ["a=b"]]
    IntOpt(_) => [["-2147483648"], ["-1"], ["0"], ["1"], ["2147483647"]]
  }
}

///|
/// Generate paired long and short option invocations from the baseline.
/// Only a pair with equivalent successful baseline parses is a valid oracle.
pub fn audit_spellings(
  baseline : @cli.CliApp,
  candidate : @cli.CliApp,
  limit~ : Int32 = 1000,
) -> SpellingAudit raise {
  guard limit > 0 else {
    raise @drift.AuditError::Invalid(
      at="spellings",
      reason="expected a positive pair limit",
    )
  }
  let cases : Array[@drift.Case] = []
  let rules : Array[@drift.MigrationRule] = []
  for command in runnable_routes(baseline) {
    command.options.sort_by_key(o => o.name)
    let fields = command.fields()
    let tail = positional_seed(command, include_optional=false)
    for option in command.options {
      guard option.short is Some(short) else { continue }
      let prefix = [
        ..command.route,
        ..option_seed(command, include_optional=false, omit=option.name),
      ]
      let expected = "--" + option.name
      let replacement = "-" + short.to_string()
      for values in spelling_values(option) {
        guard cases.length() < limit else {
          raise @drift.AuditError::Invalid(
            at="spellings",
            reason="more than \{limit} pairs; raise the limit",
          )
        }
        let argv = [..prefix, expected, ..values, ..tail]
        let id = "spelling/" + @json.to_json(argv).stringify()
        cases.push({ id, argv, fields: fields.copy(), })
        rules.push({
          case_id: id,
          edits: [{ index: prefix.length(), expected, replacement, }],
        })
      }
    }
  }
  guard !cases.is_empty() else {
    raise @drift.AuditError::Invalid(
      at="spellings",
      reason="no short options on runnable routes",
    )
  }
  let reference = capture(baseline, cases)
  let control = audit_migrations(baseline, reference, rules)
  for pair in control {
    guard pair.verified() else {
      raise @drift.AuditError::Invalid(
        at=pair.case_id,
        reason="baseline spellings differ; check the short option and required arguments",
      )
    }
  }
  { checks: audit_migrations(candidate, reference, rules), }
}
