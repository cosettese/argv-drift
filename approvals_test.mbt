///|
fn count_snapshot(count : Int32) -> @argv_drift.Snapshot raise {
  @argv_drift.capture(
    [{ id: "rollback", argv: ["down"], fields: ["steps"], }],
    (_, _) => {
      Parsed(route=["down"], bindings=[
        { name: "steps", value: Integer(Some(count)), source: Some(Default), },
      ])
    },
  )
}

///|
test "an approval requires the exact evidence and a nonempty reason" {
  let old = count_snapshot(1)
  let report = @argv_drift.compare(old, count_snapshot(2))
  let approval = @argv_drift.Approval::for_finding(
    report.findings[0],
    "OPS-14 changed the documented rollback default",
  )
  let accepted = @argv_drift.apply_approvals(report, [approval])
  assert_true(accepted.passes())
  assert_false(report.compatible())
  assert_eq(accepted.accepted[0].reason, approval.reason)
  assert_false(@argv_drift.apply_approvals(report, []).passes())
  for candidate in [count_snapshot(3), count_snapshot(1)] {
    let changed = @argv_drift.compare(old, candidate)
    try @argv_drift.apply_approvals(changed, [approval]) catch {
      @argv_drift.AuditError::Invalid(at~, ..) => assert_eq(at, "approvals")
    } noraise {
      _ => fail("approved evidence did not match the run")
    }
  }
  for
    approvals in [
      [approval, approval],
      [@argv_drift.Approval::for_finding(report.findings[0], "  ")],
    ] {
    try @argv_drift.apply_approvals(report, approvals) catch {
      @argv_drift.AuditError::Invalid(..) => ()
    } noraise {
      _ => fail("invalid approvals were applied")
    }
  }
}

///|
test "an approval round trips, but a rounded decimal cannot waive an integer change" {
  let report = @argv_drift.compare(count_snapshot(1), count_snapshot(2))
  let approval = @argv_drift.Approval::for_finding(
    report.findings[0],
    "Reviewed",
  )
  let document = "{\"approvals\":[" + approval.to_json().stringify() + "]}"
  let decoded = @argv_drift.approvals_from_json(document)
  assert_true(@argv_drift.apply_approvals(report, decoded).passes())
  let edited = document.replace(
    old="\"value\":2",
    new="\"value\":2.00000000000000001",
  )
  let altered = @argv_drift.approvals_from_json(edited)
  try @argv_drift.apply_approvals(report, altered) catch {
    @argv_drift.AuditError::Invalid(reason~, ..) =>
      assert_true(reason.contains("evidence has changed"))
  } noraise {
    _ => fail("nonidentical numeric evidence was accepted")
  }
}
