///|
test "consumer compares cmder releases with published interfaces" {
  let cases = @drift.cases_from_json(
    "{\"cases\":[{\"id\":\"nightly\",\"argv\":[],\"fields\":[\"retries\"]}]}",
  )
  let old = @cmder.cli(
    name="backup",
    options=[@cmder.int("retries", default=3)],
    run=_ => (),
  )
  let next = @cmder.cli(
    name="backup",
    options=[@cmder.int("retries", default=1)],
    run=_ => (),
  )
  let baseline = @cmder_capture.capture_stable(old, cases)
  let candidate = @cmder_capture.capture_stable(next, cases)
  let persisted = @drift.Snapshot::from_json(baseline.to_json().stringify())
  let review = @drift.compare(persisted, candidate)
  assert_false(review.compatible())
  assert_eq(review.findings[0].field, Some("retries"))
  assert_true(review.to_markdown().contains("Binding changed"))
}

///|
test "consumer verifies token splits with the standard parser adapter" {
  let command = @parser.Command::Command("backup", options=[
    @parser.OptionArg::OptionArg("dest", long="dest"),
  ])
  let routes : Array[@std_capture.RouteFields] = [
    { route: [], fields: { "dest": Scalar }, },
  ]
  let cases : Array[@drift.Case] = [
    { id: "nightly", argv: ["--dest=staging area"], fields: ["dest"], },
  ]
  let baseline = @std_capture.capture(command, cases, routes)
  let plan = @drift.plan_migration_spans(baseline, [
    {
      case_id: "nightly",
      spans: [
        {
          index: 0,
          expected: ["--dest=staging area"],
          replacement: ["--dest", "staging area"],
        },
      ],
    },
  ])
  let candidate = @std_capture.capture(
    command,
    @drift.cases_from_json(plan.cases_json().stringify()),
    routes,
  )
  let reviewed = plan.verify(candidate)
  assert_true(reviewed[0].verified())
  assert_eq(reviewed[0].candidate_argv, ["--dest", "staging area"])
}
