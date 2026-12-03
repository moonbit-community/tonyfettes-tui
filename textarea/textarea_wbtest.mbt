// These tests look inside the text area because what they check is an internal
// invariant: however the text was arrived at, the glyphs the text area holds
// are the ones its text would be cut into from scratch, and `lines` matches
// the newline count. An edit only cuts a window around itself again, so this
// is what could silently go wrong.

///|
fn check_glyphs(ta : TextArea, context : String) -> Unit raise {
  let fresh = glyphs_of(ta.text())
  let held = ta.glyphs.map(glyph => (glyph.text, glyph.width))
  let expected = fresh.map(glyph => (glyph.text, glyph.width))
  if held != expected {
    fail(
      "\{context}: the text area holds \{Repr(held)} but its text cuts into \{Repr(expected)}",
    )
  }
  if ta.cursor < 0 || ta.cursor > ta.glyphs.length() {
    fail("\{context}: the cursor is at \{ta.cursor}, outside the text")
  }
  let expected_lines = 1 + count_newlines(fresh)
  if ta.lines != expected_lines {
    fail("\{context}: line_count is \{ta.lines} but expected \{expected_lines}")
  }
}

///|
test "after any edit the glyphs are those of the text cut from scratch" {
  // Pieces chosen because what they are depends on their neighbours: marks
  // that join the letter before them, letters that join into a ligature,
  // flags made of two regional indicators, and emoji joined by a ZWJ or
  // followed by a skin tone.
  let pieces = [
    "a", "b", " ", "\n", "你", "e", "\u{301}", "\u{644}", "\u{627}", "\u{1F1E6}",
    "\u{1F1E8}", "\u{1F1F3}", "\u{1F469}", "\u{200D}", "\u{1F4BB}", "\u{1F3FD}",
    "x\u{301}y", "\u{1F1E6}\u{1F1E8}\u{1F1F3}", "\u{1F469}\u{200D}\u{1F4BB}",
  ]
  let ta = TextArea()
  // A small linear congruential generator keeps the edits varied but the
  // test deterministic.
  let mut seed = 20261014
  fn next(bound : Int32) -> Int32 {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff
    seed / 16 % bound
  }

  for step in 0..<3000 {
    // Go somewhere, then change something there.
    for _ in 0..<next(6) {
      match next(4) {
        0 => ta.move_left()
        1 => ta.move_right()
        2 => ignore(ta.move_up())
        _ => ignore(ta.move_down())
      }
    }
    match next(10) {
      0 => ta.delete_before()
      1 => ta.delete_after()
      2 => ta.delete_word_before()
      3 => ta.kill_after()
      _ => ta.insert(pieces[next(pieces.length())])
    }
    check_glyphs(ta, "step \{step}")
  }
}

///|
test "long runs that pair up are cut again as far as an edit reaches" {
  // Regional indicators pair into flags from the start of a run, so adding
  // one at the front changes every pair after it. The window around the edit
  // has to keep widening until it covers the whole run.
  let flags = "\u{1F1E6}\u{1F1E8}".repeat(200)
  let ta = TextArea(text="start \{flags} end")
  ta.move_to_start()
  for _ in 0..<6 {
    ta.move_right()
  }
  ta.insert("\u{1F1F3}")
  check_glyphs(ta, "after inserting into the run")
  ta.delete_before()
  check_glyphs(ta, "after deleting it again")
}

///|
test "an edit far inside a long line leaves the rest of the line alone" {
  let ta = TextArea(text="ab".repeat(500))
  for _ in 0..<400 {
    ta.move_left()
  }
  ta.insert("\u{301}")
  ta.insert("Z")
  check_glyphs(ta, "after the edits")
  // The mark joined the letter before it, so only "Z" added a column.
  @debug.assert_eq(ta.position(), Position(line=0, col=601))
  inspect(ta.text().length(), content="1002")
}
