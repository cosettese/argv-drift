///|
test "review groups changes by invocation without rendering user content as Markdown" {
  let forged = "deploy\n````\n# Forged heading\n<script>"
  let input : @argv_drift.Case = {
    id: forged,
    argv: ["a b", forged],
    fields: ["target", "region"],
  }
  let baseline = @argv_drift.capture([input], (_, _) => {
    Parsed(route=["deploy"], bindings=[
      { name: "target", value: Text(Some("prod")), source: Some(Argv), },
      { name: "region", value: Text(Some("east")), source: Some(Default), },
    ])
  })
  let candidate = @argv_drift.capture([input], (_, _) => {
    Parsed(route=["release"], bindings=[
      { name: "target", value: Text(Some("test")), source: Some(Argv), },
      { name: "region", value: Text(Some("west")), source: Some(Default), },
    ])
  })
  let report = @argv_drift.compare(baseline, candidate)
  let review = report.to_markdown()
  assert_true(review.contains("Findings: 3"))
  assert_true(review.contains("## Case 1"))
  assert_false(review.contains("## Case 2"))
  assert_true(review.contains("Command route changed"))
  assert_true(review.contains("Binding changed"))
  assert_true(review.contains("\"a b\""))
  assert_true(review.contains("\\n# Forged heading\\n"))
  assert_false(review.contains("\n# Forged heading\n"))
  assert_eq(report.to_markdown(), review)
  let approved = @argv_drift.apply_approvals(report, [
    @argv_drift.Approval::for_finding(report.findings[0], "Release review"),
  ]).to_markdown()
  assert_true(approved.contains("Unapproved findings: 2"))
  assert_true(approved.contains("Accepted findings: 1"))
  assert_true(approved.contains("\"reason\": \"Release review\""))
}

///|
test "release Markdown retains both compatible and blocking comparisons" {
  let suite : Array[@argv_drift.Case] = [
    { id: "help", argv: ["manual"], fields: [], },
  ]
  let old = @argv_drift.capture(suite, (_, _) => Help)
  let candidate = @argv_drift.capture(suite, (_, _) => {
    Parsed(route=["manual"], bindings=[])
  })
  let matrix = @argv_drift.compare_releases(
    [{ release: "v1", snapshot: old, }, { release: "v2", snapshot: candidate, }],
    candidate,
  ).to_markdown()
  assert_true(matrix.contains("\"release\": \"v1\""))
  assert_true(matrix.contains("\"release\": \"v2\""))
  assert_true(matrix.contains("**Compatible**"))
  assert_true(matrix.contains("**Changes detected**"))
}
