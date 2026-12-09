///|
fn date_part(text : StringView, at : String) -> Int32 raise AuditError {
  guard text.iter().all(c => c >= '0' && c <= '9') else {
    raise invalid(at, "expected an ASCII date in YYYY-MM-DD format")
  }
  @string.parse_int(text) catch {
    _ => raise invalid(at, "expected an ASCII date in YYYY-MM-DD format")
  }
}

///|
fn validate_approval_date(
  text : StringView,
  at : String,
) -> Unit raise AuditError {
  guard text.length() == 10 && text[4:5] == "-" && text[7:8] == "-" else {
    raise invalid(at, "expected an ASCII date in YYYY-MM-DD format")
  }
  let year = date_part(text[:4], at)
  let month = date_part(text[5:7], at)
  let day = date_part(text[8:], at)
  let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
  let last = match month {
    1 | 3 | 5 | 7 | 8 | 10 | 12 => 31
    4 | 6 | 9 | 11 => 30
    2 => if leap { 29 } else { 28 }
    _ => 0
  }
  guard year > 0 && day >= 1 && day <= last else {
    raise invalid(at, "date does not exist in the Gregorian calendar")
  }
}
