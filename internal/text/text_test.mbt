///|
test "ascii and control characters" {
  @debug.assert_eq(@text.width(""), 0)
  @debug.assert_eq(@text.width("hello world"), 11)
  @debug.assert_eq(@text.width("a\tb\nc\r\nd\u{1b}[0m"), 7)
  @debug.assert_eq(@text.grapheme_width(""), 0)
  @debug.assert_eq(@text.grapheme_width("\n"), 0)
  @debug.assert_eq(@text.grapheme_width("\r\n"), 0)
  @debug.assert_eq(@text.grapheme_width("\u{7f}"), 0)
  @debug.assert_eq(@text.grapheme_width("\u{9f}"), 0)
  assert_true(@text.is_control("\t"))
  assert_true(@text.is_control("\r\n"))
  assert_true(@text.is_control("\u{1b}"))
  assert_true(@text.is_control("\u{85}"))
  assert_true(!@text.is_control("a"))
  assert_true(!@text.is_control("你"))
}

///|
test "wide CJK, fullwidth, and ambiguous width" {
  @debug.assert_eq(@text.width("你好"), 4)
  @debug.assert_eq(@text.width("a你好b"), 6)
  @debug.assert_eq(@text.width("ｈｅｌｌｏ"), 10)
  @debug.assert_eq(@text.width("·", cjk=false), 1)
  @debug.assert_eq(@text.width("·", cjk=true), 2)
  @debug.assert_eq(@text.width("αβγ", cjk=false), 3)
  @debug.assert_eq(@text.width("αβγ", cjk=true), 6)
}

///|
test "combining marks, zero-width, and hangul jamo" {
  @debug.assert_eq(@text.width("e\u{0301}"), 1)
  @debug.assert_eq(@text.width("你\u{0301}"), 2)
  @debug.assert_eq(@text.width("a\u{200B}b"), 2)
  @debug.assert_eq(@text.width("\u{00AD}"), 0)
  @debug.assert_eq(@text.width("\u{1100}\u{1161}\u{11A8}"), 2)
  @debug.assert_eq(@text.grapheme_width("\u{115F}"), 2)
  @debug.assert_eq(@text.grapheme_width("\u{1160}"), 0)
  @debug.assert_eq(@text.grapheme_width("\u{11A8}"), 0)
}

///|
test "emoji, ZWJ, skin tones, variation selectors, flags, and keycaps" {
  // Default emoji presentation
  @debug.assert_eq(@text.width("😀"), 2)
  @debug.assert_eq(@text.width("👩"), 2)
  // ZWJ sequences count as a single 2-column cluster
  @debug.assert_eq(@text.width("👩‍🔬"), 2)
  @debug.assert_eq(@text.width("👨‍👩‍👧‍👦"), 2)
  @debug.assert_eq(@text.width("🏳️‍🌈"), 2)
  @debug.assert_eq(@text.width("❤️‍🔥"), 2)
  // Emoji modifier (skin tone), including non-Emoji_Presentation base U+261D
  @debug.assert_eq(@text.width("👋🏽"), 2)
  @debug.assert_eq(@text.width("☝🏽"), 2)
  // Variation selectors: VS15 forces text (1), VS16 forces emoji (2)
  @debug.assert_eq(@text.width("\u{2764}"), 1)
  @debug.assert_eq(@text.width("\u{2764}\u{FE0F}"), 2)
  @debug.assert_eq(@text.width("\u{231A}"), 2)
  @debug.assert_eq(@text.width("\u{231A}\u{FE0E}"), 1)
  // VS16 on a non-emoji character does not widen it
  @debug.assert_eq(@text.width("a\u{FE0F}"), 1)
  // Regional indicator flag pair vs lone regional indicator
  @debug.assert_eq(@text.width("🇺🇸"), 2)
  @debug.assert_eq(@text.width("🇺"), 1)
  // Keycap sequence with VS16 vs without VS16
  @debug.assert_eq(@text.width("1\u{FE0F}\u{20E3}"), 2)
  @debug.assert_eq(@text.width("#\u{FE0F}\u{20E3}"), 2)
  @debug.assert_eq(@text.width("1\u{20E3}"), 1)
  // Tag sequence (England flag)
  @debug.assert_eq(@text.width("🏴󠁧󠁢󠁥󠁮󠁧󠁿"), 2)
}

///|
test "clusters cursor is lossless and exposes widths and control flag" {
  let input = "a你\u{200B}e\u{0301}\n👨‍👩‍👧‍👦"
  let items = []
  let rebuilt = StringBuilder()
  for cluster in @text.clusters(input) {
    rebuilt.write_stringview(cluster.text)
    items.push((cluster.text.to_owned(), cluster.width, cluster.is_control()))
  }
  @debug.assert_eq(rebuilt.to_string(), input)
  @debug.assert_eq(items, [
    ("a", 1, false),
    ("你", 2, false),
    ("\u{200B}", 0, false),
    ("e\u{0301}", 1, false),
    ("\n", 0, true),
    ("👨‍👩‍👧‍👦", 2, false),
  ])
}

///|
test "clusters cursor forwards line break opportunities" {
  let cursor = @text.clusters("ab c")
  let out = []
  for cluster in cursor {
    out.push((cluster.text.to_owned(), cursor.line_break()))
  }
  debug_inspect(
    out,
    content=(
      #|[
      #|  ("a", Prohibited),
      #|  ("b", Prohibited),
      #|  (" ", Allowed),
      #|  ("c", Mandatory),
      #|]
    ),
  )
}
