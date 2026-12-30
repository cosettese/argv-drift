///|
fn approval_fixture(
  route~ : String = "up",
  revision~ : String = old_revision,
  extra~ : Bool = false,
  change_extra~ : Bool = false,
  candidate~ : String = new_revision,
) -> @argv_drift.EvidenceReview raise {
  let cases : Array[@argv_drift.Case] = [
    {
      id: "ci",
      argv: ["run"],
      fields: if extra {
        ["steps", "extra"]
      } else {
        ["steps"]
      },
    },
  ]
  fn snap(n : Int32) -> @argv_drift.Snapshot raise {
    @argv_drift.capture(cases, (_, _) => {
      let bindings : Array[@argv_drift.Binding] = [
        { name: "steps", value: Integer(Some(n)), source: Some(Default), },
      ]
      if extra {
        if change_extra && n == 2 {
          bindings.push({
            name: "extra",
            value: Text(Some("fast")),
            source: Some(Default),
          })
        } else {
          bindings.push({ name: "extra", value: Text(None), source: None, })
        }
      }
      Parsed(route=[route], bindings~)
    })
  }
  @argv_drift.verify_evidence(
    @argv_drift.Evidence::attach(snap(1), capture_id(revision)),
    @argv_drift.Evidence::attach(snap(2), capture_id(candidate)),
    {
      tool: "test/backup",
      collector: "parser@1",
      baseline_revision: revision,
      candidate_revision: candidate,
      suite_sha256: @argv_drift.suite_sha256(cases),
    },
  )
}

///|
test "draft entries for the same invocation own independent nested context" {
  let review = approval_fixture(extra=true, change_extra=true)
  let draft = review.approval_draft()
  let original = draft.stringify()
  guard draft
    is {
      "approvals": [
        {
          "context": {
            "argv": Array(args),
            "after": { "bindings": [Object(binding), ..], .. },
            ..
          },
          ..
        },
        { "context": sibling, .. },
      ],
      ..
    } else {
    fail("expected two changes for one invocation")
  }
  let unchanged = sibling.stringify()
  args[0] = "preview"
  binding["value"] = "slow"
  assert_eq(sibling.stringify(), unchanged)
  assert_eq(review.approval_draft().stringify(), original)
  let edited = draft
    .stringify()
    .replace_all(old="\"reason\":\"\"", new="\"reason\":\"approved\"")
  try review.check_approvals(edited, as_of="2028-04-01") catch {
    @argv_drift.AuditError::Invalid(at~, ..) =>
      assert_eq(at, "$/approvals/0/context")
  } noraise {
    _ => fail("edited context passed")
  }
  let signed = original.replace_all(
    old="\"reason\":\"\"",
    new="\"reason\":\"approved\"",
  )
  assert_true(review.check_approvals(signed, as_of="2028-04-01").passes())
}

///|
test "context approval distinguishes identical findings on another route or baseline" {
  let first = approval_fixture()
  let doc = first
    .approval_draft()
    .stringify()
    .replace(old="\"reason\":\"\"", new="\"reason\":\"reviewed\"")
  assert_true(first.check_approvals(doc, as_of="2026-11-10").passes())
  assert_true(
    approval_fixture(candidate="b".repeat(40))
    .check_approvals(doc, as_of="2026-11-10")
    .passes(),
  )
  for
    (review, path) in [
      (approval_fixture(route="down"), "$/approvals/0/context"),
      (approval_fixture(extra=true), "$/suite_sha256"),
      (approval_fixture(revision="a".repeat(40)), "$/baseline"),
    ] {
    assert_eq(first.report.to_json(), review.report.to_json())
    try review.check_approvals(doc, as_of="2026-11-10") catch {
      @argv_drift.AuditError::Invalid(at~, ..) => assert_eq(at, path)
    } noraise {
      _ => fail("reused an unrelated approval")
    }
  }
}

///|
test "contextual drafts require reasons, preserve expiry and reject legacy documents" {
  let review = approval_fixture()
  let draft = review.approval_draft().stringify()
  let approved = draft.replace(
    old="\"reason\":\"\"",
    new="\"reason\":\"approved\",\"expires_on\":\"2028-02-29\"",
  )
  for
    bad in [
      draft,
      "{\"approvals\":[]}",
      approved.replace(old="\"context\":", new="\"unknown\":true,\"context\":"),
      approved,
    ] {
    try review.check_approvals(bad, as_of="2028-03-01") catch {
      @argv_drift.AuditError::Invalid(..) => ()
    } noraise {
      _ => fail("accepted an invalid decision")
    }
  }
  assert_true(review.check_approvals(approved, as_of="2028-02-29").passes())
}

///|
test "context check recomputes outstanding findings from the reviewed snapshots" {
  let review = approval_fixture()
  guard review.approval_draft() is Object(fields) else {
    fail("expected object")
  }
  fields["approvals"] = Json::array([])
  review.report.findings.clear()
  let decision = review.check_approvals(
    Json::object(fields).stringify(),
    as_of="2028-01-01",
  )
  assert_false(decision.passes())
  assert_eq(decision.unapproved.length(), 1)
}
