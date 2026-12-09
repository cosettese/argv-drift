///|
fn build(revised : Bool) -> @parser.Command {
  @parser.Command::Command(
    "ship",
    flags=[
      @parser.FlagArg::FlagArg("verbose", short='v', global=true, action=Count),
    ],
    subcommands=[
      @parser.Command::Command(
        "deploy",
        options=[
          @parser.OptionArg::OptionArg("target", long="target", env="TARGET"),
          @parser.OptionArg::OptionArg("region", long="region", default_values=[
            if revised {
              "west"
            } else {
              "east"
            },
          ]),
          @parser.OptionArg::OptionArg(
            "label",
            long=if revised { "tag" } else { "label" },
            action=Append,
          ),
        ],
        positionals=[
          @parser.PositionArg::PositionArg(
            "paths",
            num_args=@parser.ValueRange::ValueRange(lower=1),
          ),
        ],
      ),
    ],
  )
}

///|
fn deploy_schema() -> Array[@argparse.RouteFields] {
  [
    {
      route: ["deploy"],
      fields: {
        "verbose": Counter,
        "target": Scalar,
        "region": Scalar,
        "label": RepeatedOption,
        "paths": Positional,
      },
    },
  ]
}

///|
test "standard argparse preserves repeated values, globals, sources and literal paths" {
  let cases : Array[@drift.Case] = [
    {
      id: "deploy/build",
      argv: [
        "-vv", "deploy", "--label", "one", "--label", "two", "--", "file name", "-raw",
      ],
      fields: ["target", "region", "verbose", "paths", "label"],
    },
  ]
  let snapshot = @argparse.capture(build(false), cases, deploy_schema(), env={
    "TARGET": "staging",
  })
  let enc = snapshot.to_json().stringify()
  assert_true(enc.contains("\"value\":[\"one\",\"two\"],\"source\":\"argv\""))
  assert_true(enc.contains("\"value\":[\"file name\",\"-raw\"]"))
  assert_true(enc.contains("\"value\":2,\"source\":\"argv\""))
  assert_true(enc.contains("\"value\":\"staging\",\"source\":\"environment\""))
  assert_true(enc.contains("\"value\":\"east\",\"source\":\"default\""))
  assert_true(enc.contains("\"kind\":\"option_values\""))
  assert_eq(@drift.Snapshot::from_json(enc).to_json().stringify(), enc)
}

///|
test "renamed option is verified only if the candidate preserves other observed bindings" {
  let schema = deploy_schema()
  let cases : Array[@drift.Case] = [
    {
      id: "explicit",
      argv: ["deploy", "--region", "east", "--label", "one", "app"],
      fields: ["region", "label"],
    },
    {
      id: "implicit",
      argv: ["deploy", "--label", "one", "app"],
      fields: ["region", "label"],
    },
  ]
  let before = @argparse.capture(build(false), cases, schema)
  let after = @argparse.capture(build(true), cases, schema)
  assert_false(@drift.compare(before, after).compatible())
  let results = @argparse.audit_migrations(
    build(true),
    before,
    [
      {
        case_id: "implicit",
        edits: [{ index: 1, expected: "--label", replacement: "--tag", }],
      },
      {
        case_id: "explicit",
        edits: [{ index: 3, expected: "--label", replacement: "--tag", }],
      },
    ],
    schema,
  )
  assert_eq(results[0].case_id, "explicit")
  assert_true(results[0].verified())
  assert_false(results[1].verified())
  assert_eq(results[1].findings[0].field, Some("region"))
}

///|
test "unmapped and multi-value scalar bindings are rejected without losing values" {
  let input : @drift.Case = {
    id: "deploy",
    argv: ["deploy", "--label", "one", "--label", "two", "app"],
    fields: ["label"],
  }
  let incomplete : Array[Array[@argparse.RouteFields]] = [
    [],
    [{ route: ["deploy"], fields: Map([]), }],
    [{ route: ["deploy"], fields: { "label": Scalar }, }],
  ]
  for schemas in incomplete {
    try @argparse.capture(build(false), [input], schemas) catch {
      @drift.AuditError::Invalid(..) => ()
      error => fail("unexpected error: \{error}")
    } noraise {
      _ => fail("incomplete evidence was accepted")
    }
  }
  let valid = @argparse.capture(build(false), [input], deploy_schema())
  assert_true(@drift.compare(valid, valid).compatible())
}
