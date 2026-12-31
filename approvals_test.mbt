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
test "expiring approvals round trip and require an explicit date" {
  let report = @argv_drift.compare(count_snapshot(1), count_snapshot(2))
  let approval = @argv_drift.Approval::for_finding(
    report.findings[0],
    "Migration period",
  ).with_expiry("2028-02-29")
  let document = "{\"approvals\":[" + approval.to_json().stringify() + "]}"
  let entries = @argv_drift.approvals_from_json(document)
  assert_eq(entries[0].expires_on, Some("2028-02-29"))
  assert_true(
    @argv_drift.apply_approvals_on(report, entries, "2027-12-31").passes(),
  )
  assert_true(
    @argv_drift.apply_approvals_on(report, entries, "2028-02-29").passes(),
  )
  try @argv_drift.apply_approvals(report, entries) catch {
    @argv_drift.AuditError::Invalid(reason~, ..) =>
      assert_true(reason.contains("explicit policy date"))
  } noraise {
    _ => fail("expiry was ignored")
  }
  try @argv_drift.apply_approvals_on(report, entries, "2028-03-01") catch {
    @argv_drift.AuditError::Invalid(reason~, ..) =>
      assert_true(reason.contains("expired on 2028-02-29"))
  } noraise {
    _ => fail("approval passed after expiry")
  }
}

///|
test "policy dates require real Gregorian days and canonical ASCII" {
  let report = @argv_drift.compare(count_snapshot(1), count_snapshot(2))
  let approval = @argv_drift.Approval::for_finding(
    report.findings[0],
    "Temporary",
  )
  for
    day in [
      "1900-02-29", "0000-01-01", "2027-04-31", "2027-00-01", "2027-01-00", "2027-2-01",
      "202７-01-01",
    ] {
    try approval.with_expiry(day) catch {
      @argv_drift.AuditError::Invalid(at~, ..) => assert_eq(at, "expires_on")
    } noraise {
      _ => fail("accepted invalid date " + day)
    }
    try @argv_drift.apply_approvals_on(report, [], day) catch {
      @argv_drift.AuditError::Invalid(at~, ..) => assert_eq(at, "as_of")
    } noraise {
      _ => fail("accepted invalid policy date " + day)
    }
  }
  assert_eq(approval.with_expiry("2000-02-29").expires_on, Some("2000-02-29"))
  assert_eq(approval.with_expiry("9999-12-31").expires_on, Some("9999-12-31"))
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

///|
test "editing exported approval evidence cannot authorize a different change" {
  let base = count_snapshot(1)
  let report = @argv_drift.compare(base, count_snapshot(2))
  let approval = @argv_drift.Approval::for_finding(
    report.findings[0],
    "Allow two steps",
  )
  let original = approval.to_json().stringify()
  guard approval.to_json() is { "finding": { "after": Object(after), .. }, .. } else {
    fail("missing approved binding")
  }
  after["value"] = 5
  let changed = @argv_drift.compare(base, count_snapshot(5))
  try @argv_drift.apply_approvals(changed, [approval]) catch {
    @argv_drift.AuditError::Invalid(reason~, ..) =>
      assert_true(reason.contains("evidence has changed"))
  } noraise {
    _ => fail("editing a JSON export changed the approved value")
  }
  assert_eq(approval.to_json().stringify(), original)
  assert_true(@argv_drift.apply_approvals(report, [approval]).passes())
}

///|
test "report and review exports detach nested arrays from retained evidence" {
  let cases : Array[@argv_drift.Case] = [
    { id: "publish", argv: ["push"], fields: [], },
  ]
  let base = @argv_drift.capture(cases, (_, _) => {
    Parsed(route=["push"], bindings=[])
  })
  let next = @argv_drift.capture(cases, (_, _) => {
    Parsed(route=["remote", "push"], bindings=[])
  })
  let report = @argv_drift.compare(base, next)
  let approval = @argv_drift.Approval::for_finding(
    report.findings[0],
    "Allow remote route",
  )
  let expected = report.to_json().stringify()
  let original = approval.to_json().stringify()
  guard report.to_json()
    is { "findings": [{ "before": Array(before), .. }], .. } else {
    fail("missing route")
  }
  before[0] = "other"
  assert_eq(report.to_json().stringify(), expected)
  let review = @argv_drift.apply_approvals(report, [approval])
  guard review.to_json()
    is { "accepted": [{ "finding": { "after": Array(after), .. }, .. }], .. } else {
    fail("missing accepted route")
  }
  after[0] = "local"
  assert_eq(approval.to_json().stringify(), original)
  assert_eq(report.to_json().stringify(), expected)
}

///|
test "mutating a source finding cannot rewrite a prior approval" {
  let report = @argv_drift.compare(count_snapshot(1), count_snapshot(2))
  let approval = @argv_drift.Approval::for_finding(
    report.findings[0],
    "Allow two steps",
  )
  let original = approval.to_json().stringify()
  guard report.findings[0].after is Object(binding) else {
    fail("missing binding")
  }
  binding["value"] = 8
  assert_eq(approval.to_json().stringify(), original)
}

///|
test "a reason made only of Unicode spaces is blank" {
  for reason in ["\u{3000}", "\u{a0}\u{2003}", " \u{3000}\t"] {
    let doc = "{\"approvals\":[{\"reason\":" +
      Json::string(reason).stringify() +
      ",\"finding\":{\"case_id\":\"a\",\"argv\":[],\"kind\":\"route_changed\",\"field\":null,\"before\":[],\"after\":[\"b\"]}}]}"
    try @argv_drift.approvals_from_json(doc) catch {
      @argv_drift.AuditError::Invalid(at~, ..) =>
        assert_eq(at, "$/approvals/0/reason")
    } noraise {
      _ => fail("blank reason accepted")
    }
  }
}
