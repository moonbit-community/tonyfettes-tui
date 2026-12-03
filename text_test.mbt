///|
fn render_wrapped(paragraph : @tui.Paragraph, width : Int32) -> String {
  let height = paragraph.height(width~)
  let frame = @tui.Frame(width~, height~)
  frame.paragraph(frame.area(), paragraph, wrap=true)
  frame.to_text()
}

///|
test "span normalizes line breaks to spaces and drops other control characters" {
  @debug.assert_eq(@tui.Span("a\nb").text, "a b")
  @debug.assert_eq(@tui.Span("a\r\nb").text, "a b")
  @debug.assert_eq(@tui.Span("a\rb").text, "a b")
  @debug.assert_eq(@tui.Span("a\tb\u{1b}[0mc\u{7f}").text, "ab[0mc")
  @debug.assert_eq(@tui.Paragraph("a\r\nb\nc\rd").to_text(), "a b c d")
}

///|
test "paragraph width counts display columns across runs" {
  @debug.assert_eq(@tui.Paragraph("hello").width(), 5)
  @debug.assert_eq(@tui.Paragraph("你好").width(), 4)
  @debug.assert_eq(
    @tui.Paragraph("> ")..push_text("你好")..push_text("!").width(),
    7,
  )
  @debug.assert_eq(@tui.Paragraph("").width(), 0)
}

///|
test "control characters take no width and are not part of the paragraph" {
  let paragraph = @tui.Paragraph("a\tb\u{1b}[0mc")
  @debug.assert_eq(paragraph.width(), 6)
  inspect(
    paragraph.to_text(),
    content=(
      #|ab[0mc
    ),
  )
}

///|
test "ToParagraph converts strings, spans, arrays, and builder pushes identically" {
  let red = @tui.Style(fg=Basic(Red))
  let from_array = @tui.Paragraph([
    @tui.Span("ab", style=red),
    @tui.Span("cd", style=red),
    @tui.Span("ef"),
  ])
  let built = @tui.Paragraph(@tui.Span("ab", style=red))
    ..push_span(Span("cd", style=red))
    ..push_text("ef")
  @debug.assert_eq(built, from_array)
  @debug.assert_eq(
    built,
    @tui.Paragraph(@tui.Span("abcd", style=red))..push_text("ef"),
  )
  @debug.assert_eq(
    @tui.Paragraph("ab")..push_text("cd"),
    @tui.Paragraph("abcd"),
  )
  @debug.assert_eq(@tui.Paragraph("abcd"[:2]), @tui.Paragraph("ab"))
  @debug.assert_eq(@tui.Paragraph("")..push_span(Span("")), @tui.Paragraph(""))
  // Combining mark pushed separately stays part of the base character's cluster.
  let combined = @tui.Paragraph("e")..push_text("\u{0301}", style=red)
  @debug.assert_eq(combined.width(), 1)
  @debug.assert_eq(combined.to_text(), "e\u{0301}")
  @debug.assert_eq(combined, @tui.Paragraph("e\u{0301}"))
}

///|
test "wrap breaks at the last space that fits and drops it" {
  let paragraph = @tui.Paragraph("the quick brown fox jumps")
  @debug.assert_eq(paragraph.height(width=10), 3)
  inspect(
    render_wrapped(paragraph, 10),
    content=(
      #|the quick
      #|brown fox
      #|jumps
    ),
  )
  @debug.assert_eq(paragraph.height(width=100), 1)
  inspect(
    render_wrapped(paragraph, 100),
    content=(
      #|the quick brown fox jumps
    ),
  )
}

///|
test "wrap breaks a long word and text without spaces at the edge" {
  inspect(
    render_wrapped(@tui.Paragraph("abcdefghij"), 4),
    content=(
      #|abcd
      #|efgh
      #|ij
    ),
  )
  // Three wide graphemes would need six columns, so two fit per line of five.
  inspect(
    render_wrapped(@tui.Paragraph("你好世界你"), 5),
    content=(
      #|你好
      #|世界
      #|你
    ),
  )
  inspect(
    render_wrapped(@tui.Paragraph("see abcdefghij now"), 6),
    content=(
      #|see
      #|abcdef
      #|ghij
      #|now
    ),
  )
}

///|
test "wrap keeps an empty paragraph and handles widths that fit nothing" {
  @debug.assert_eq(@tui.Paragraph("").height(width=10), 1)
  inspect(render_wrapped(@tui.Paragraph(""), 10), content="")
  @debug.assert_eq(@tui.Paragraph("abc").height(width=0), 0)
  // A wide grapheme cannot fit in one column and is left out.
  inspect(
    render_wrapped(@tui.Paragraph("a你b"), 1),
    content=(
      #|a
      #|b
    ),
  )
}

///|
test "wrap keeps each grapheme's style across span boundaries" {
  let red = @tui.Style(fg=Basic(Red))
  let plain = @tui.Style()
  let paragraph = @tui.Paragraph(@tui.Span("ab cd", style=red))..push_text(
    "ef gh",
  )
  // "cdef" is one word even though it spans two styles.
  let frame = @tui.Frame(width=6, height=paragraph.height(width=6))
  frame.paragraph(frame.area(), paragraph, wrap=true)
  inspect(
    frame.to_text(),
    content=(
      #|ab
      #|cdef
      #|gh
    ),
  )
  @debug.assert_eq(frame.style_at(row=0, col=0), red)
  @debug.assert_eq(frame.style_at(row=0, col=1), red)
  @debug.assert_eq(frame.style_at(row=1, col=0), red)
  @debug.assert_eq(frame.style_at(row=1, col=1), red)
  @debug.assert_eq(frame.style_at(row=1, col=2), plain)
  @debug.assert_eq(frame.style_at(row=1, col=3), plain)
  @debug.assert_eq(frame.style_at(row=2, col=0), plain)
}

///|
test "wrapped rows never exceed the requested width" {
  let paragraph = @tui.Paragraph(
    "MoonBit 是一个 end-to-end 的编程语言工具链, for cloud and edge computing.",
  )
  for width in 1..<40 {
    let height = paragraph.height(width~)
    assert_true(height > 0)
    let frame = @tui.Frame(width~, height~)
    frame.paragraph(frame.area(), paragraph, wrap=true)
    for row in frame.to_text().split("\n") {
      assert_true(@tui.Paragraph(row).width() <= width)
    }
  }
}
