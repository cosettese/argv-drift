///|
test "reduction preserves the exact short option rebind across real parses" {
  let old = cli_app(false)
  let new = cli_app(true)
  let input : @drift.Case = {
    id: "deploy",
    argv: [
      "deploy", "--region", "west", "-p", "prod", "--dry-run", "--", "file",
    ],
    fields: ["project", "profile", "paths", "region", "dry-run"],
  }
  let changes = @drift.compare(
    @cmder.capture(old, [input]),
    @cmder.capture(new, [input]),
  )
  let target = changes.findings[0]
  let result = @cmder.minimize_regression(old, new, input, target)
  assert_true(result.complete)
  assert_eq(result.reduced.argv, ["deploy", "-p", "prod"])
  assert_eq(result.kept_indices, [0, 3, 4])
  assert_eq(result.report.findings.length(), 2)
  assert_eq(input.argv.length(), 8)
  for i in 0..<result.reduced.argv.length() {
    let args = result.reduced.argv
    let smaller = { ..input, argv: [..args[:i], ..args[i + 1:]], }
    let check = @drift.compare(
      @cmder.capture(old, [smaller]),
      @cmder.capture(new, [smaller]),
    )
    assert_true(check.compatible())
  }
  let partial = @cmder.minimize_regression(old, new, input, target, budget=1)
  assert_false(partial.complete)
  assert_eq(partial.attempts, 1)
  assert_eq(partial.reduced, input)
  try @cmder.minimize_regression(old, old, input, target) catch {
    @drift.AuditError::Invalid(..) => ()
    _ => fail("wrong error")
  } noraise {
    _ => fail("stale finding accepted")
  }
}
