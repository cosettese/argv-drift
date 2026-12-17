///|
let old_revision = "0123456789abcdef0123456789abcdef01234567"

///|
let new_revision = "fedcba9876543210fedcba9876543210fedcba98"

///|
fn capture_id(revision : String) -> @argv_drift.CaptureIdentity {
  { tool: "test/backup", revision, collector: "parser@1", }
}

///|
test "canonical digest ignores case and field order and preserves literal argv" {
  let one : @argv_drift.Case = {
    id: "backup",
    argv: ["--", "資料 set"],
    fields: ["source", "mode"],
  }
  let two : @argv_drift.Case = { id: "status", argv: [], fields: [], }
  let digest = @argv_drift.suite_sha256([one, two])
  assert_eq(
    digest, "3dd0331ad9d5c754d756eb6b61694dcf34a0a232d62cdae3698ee015e0f8f690",
  )
  assert_eq(
    digest,
    @argv_drift.suite_sha256([two, { ..one, fields: one.fields.rev(), }]),
  )
  assert_false(
    digest == @argv_drift.suite_sha256([{ ..one, argv: one.argv.rev(), }, two]),
  )
  assert_false(
    digest == @argv_drift.suite_sha256([{ ..one, fields: ["source"], }, two]),
  )
  let snapshot = @argv_drift.capture([one, two], (_, _) => Help)
  let evidence = @argv_drift.Evidence::attach(
    snapshot,
    capture_id(old_revision),
  )
  assert_eq(evidence.suite_sha256, digest)
  let json = evidence.to_json().stringify()
  assert_eq(@argv_drift.Evidence::from_json(json).to_json().stringify(), json)
  let altered = json.replace(old="資料 set", new="資料 diff")
  try @argv_drift.Evidence::from_json(altered) catch {
    @argv_drift.AuditError::Invalid(at~, ..) => assert_eq(at, "$/suite_sha256")
  } noraise {
    _ => fail("accepted mismatched suite digest")
  }
}

///|
test "evidence compares behavior only after both independent expectations match" {
  let cases : Array[@argv_drift.Case] = [
    { id: "backup", argv: ["daily"], fields: [], },
  ]
  let original = @argv_drift.capture(cases, (_, _) => {
    Parsed(route=["run"], bindings=[])
  })
  let changed = @argv_drift.capture(cases, (_, _) => {
    Rejected(code="unknown_command", message="daily was removed")
  })
  let unrelated = @argv_drift.capture([{ ..cases[0], argv: ["weekly"], }], (
    _,
    _,
  ) => Help)
  let baseline = @argv_drift.Evidence::attach(
    original,
    capture_id(old_revision),
  )
  let candidate = @argv_drift.Evidence::attach(
    changed,
    capture_id(new_revision),
  )
  let expected : @argv_drift.EvidenceExpectation = {
    tool: "test/backup",
    collector: "parser@1",
    baseline_revision: old_revision,
    candidate_revision: new_revision,
    suite_sha256: @argv_drift.suite_sha256(cases),
  }
  let review = @argv_drift.verify_evidence(baseline, candidate, expected)
  assert_eq(review.report.findings[0].kind, OutcomeChanged)
  assert_true(review.to_markdown().contains(new_revision))
  let wrong_tool = @argv_drift.Evidence::attach(changed, {
    ..capture_id(new_revision),
    tool: "other/backup",
  })
  let wrong_parser = @argv_drift.Evidence::attach(changed, {
    ..capture_id(new_revision),
    collector: "parser@2",
  })
  let wrong_suite = @argv_drift.Evidence::attach(
    unrelated,
    capture_id(new_revision),
  )
  for
    (wrong, path) in [
      (baseline, "candidate/identity/revision"),
      (wrong_tool, "candidate/identity/tool"),
      (wrong_parser, "candidate/identity/collector"),
      (wrong_suite, "candidate/suite_sha256"),
    ] {
    try @argv_drift.verify_evidence(baseline, wrong, expected) catch {
      @argv_drift.AuditError::Invalid(at~, ..) => assert_eq(at, path)
    } noraise {
      _ => fail("comparison accepted incorrect provenance")
    }
  }
}

///|
test "identity lengths are checked for both tool and collector" {
  let snapshot = @argv_drift.capture(
    [{ id: "sample", argv: [], fields: [], }],
    (_, _) => Help,
  )
  let limit = "a".repeat(256)
  let identity = { ..capture_id(old_revision), tool: limit, collector: limit, }
  ignore(@argv_drift.Evidence::attach(snapshot, identity))
  for
    (invalid, path) in [
      ({ ..identity, tool: limit + "b", }, "identity/tool"),
      ({ ..identity, collector: limit + "b", }, "identity/collector"),
    ] {
    try @argv_drift.Evidence::attach(snapshot, invalid) catch {
      @argv_drift.AuditError::Invalid(at~, reason~) => {
        assert_eq(at, path)
        assert_true(reason.contains("256"))
      }
    } noraise {
      _ => fail("accepted an overlong capture identifier")
    }
  }
}

///|
test "evidence rejects malformed revisions, duplicate keys and unsupported fields" {
  let snapshot = @argv_drift.capture(
    [{ id: "sample", argv: [], fields: [], }],
    (_, _) => Help,
  )
  for
    revision in ["main", "01234567", "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"] {
    try @argv_drift.Evidence::attach(snapshot, capture_id(revision)) catch {
      @argv_drift.AuditError::Invalid(at~, ..) =>
        assert_eq(at, "identity/revision")
    } noraise {
      _ => fail("accepted a noncanonical revision")
    }
  }
  let document = @argv_drift.Evidence::attach(
      snapshot,
      capture_id(old_revision),
    )
    .to_json()
    .stringify()
  for
    malformed in [
      document.replace(old="\"tool\":", new="\"unknown\":false,\"tool\":"),
      document.replace(old="\"tool\":", new="\"tool\":\"duplicate\",\"tool\":"),
      document.replace(
        old="\"outcome\":",
        new="\"unsupported\":false,\"outcome\":",
      ),
    ] {
    try @argv_drift.Evidence::from_json(malformed) catch {
      @argv_drift.AuditError::Invalid(..) => ()
    } noraise {
      _ => fail("ignored unknown or duplicate evidence")
    }
  }
}
