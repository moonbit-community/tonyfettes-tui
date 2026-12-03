///|
test "paragraph paints into its area" {
  let frame = @tui.Frame(width=10, height=2)
  frame.paragraph(
    @tui.Rect(row=0, col=2, width=8, height=1),
    @tui.Paragraph("hi"),
  )
  frame.paragraph(
    @tui.Rect(row=1, col=0, width=10, height=1),
    @tui.Paragraph("there"),
  )
  inspect(
    frame.to_text(),
    content=(
      #|  hi
      #|there
    ),
  )
}

///|
test "wide graphemes take two columns" {
  let frame = @tui.Frame(width=10, height=1)
  frame.paragraph(
    @tui.Rect(row=0, col=0, width=10, height=1),
    @tui.Paragraph("你好"),
  )
  frame.paragraph(
    @tui.Rect(row=0, col=4, width=6, height=1),
    @tui.Paragraph("a"),
  )
  inspect(
    frame.to_text(),
    content=(
      #|你好a
    ),
  )
}

///|
test "paragraph is clipped at the frame edges" {
  let frame = @tui.Frame(width=4, height=2)
  // "ab" fits; the wide grapheme would need columns 3 and 4, so painting
  // stops there and "c" is not shifted into its place.
  frame.paragraph(
    @tui.Rect(row=0, col=1, width=4, height=1),
    @tui.Paragraph("ab你c"),
  )
  frame.paragraph(
    @tui.Rect(row=1, col=-2, width=6, height=1),
    @tui.Paragraph("abcdef"),
  )
  frame.paragraph(
    @tui.Rect(row=5, col=0, width=4, height=1),
    @tui.Paragraph("off"),
  )
  frame.paragraph(
    @tui.Rect(row=-1, col=0, width=4, height=1),
    @tui.Paragraph("off"),
  )
  inspect(
    frame.to_text(),
    content=(
      #| ab
      #|cdef
    ),
  )
}

///|
test "control characters never become cell content" {
  let frame = @tui.Frame(width=20, height=1)
  frame.paragraph(frame.area(), @tui.Paragraph("a\u{1b}[31mb\tc\nd\u{7f}e"))
  inspect(
    frame.to_text(),
    content=(
      #|a[31mbc de
    ),
  )
}

///|
test "overwriting half of a wide grapheme blanks the other half" {
  let frame = @tui.Frame(width=6, height=2)
  frame.paragraph(
    @tui.Rect(row=0, col=0, width=6, height=1),
    @tui.Paragraph("你好"),
  )
  frame.paragraph(
    @tui.Rect(row=0, col=1, width=5, height=1),
    @tui.Paragraph("x"),
  )
  frame.paragraph(
    @tui.Rect(row=1, col=0, width=6, height=1),
    @tui.Paragraph("你好"),
  )
  frame.paragraph(
    @tui.Rect(row=1, col=2, width=4, height=1),
    @tui.Paragraph("x"),
  )
  inspect(
    frame.to_text(),
    content=(
      #| x好
      #|你x
    ),
  )
}

///|
test "paragraph paints with alignment in its area" {
  let frame = @tui.Frame(width=12, height=3)
  let rows = @tui.Layout::vertical([Length(1), Length(1), Length(1)]).split(
    frame.area(),
  )
  frame.paragraph(rows[0], @tui.Paragraph("left"))
  frame.paragraph(rows[1], @tui.Paragraph("mid"), align=Center)
  frame.paragraph(rows[2], @tui.Paragraph("right"), align=Right)
  inspect(
    frame.to_text(),
    content=(
      #|left
      #|    mid
      #|       right
    ),
  )
}

///|
test "paragraph is clipped to its area, not just to the frame" {
  let frame = @tui.Frame(width=12, height=2)
  frame.paragraphs(frame.area(), [
    @tui.Paragraph("............"),
    @tui.Paragraph("............"),
  ])
  let area = @tui.Rect(row=0, col=2, width=5, height=1)
  frame.paragraph(area, @tui.Paragraph("abc")..push_text("defgh"))
  // A wide grapheme that would cross the area's edge is cut, and so is
  // everything after it.
  frame.paragraph(
    @tui.Rect(row=1, col=2, width=5, height=1),
    @tui.Paragraph("ab你好c"),
  )
  inspect(
    frame.to_text(),
    content=(
      #|..abcde.....
      #|..ab你......
    ),
  )
}

///|
test "an area outside the frame paints nothing" {
  let frame = @tui.Frame(width=4, height=1)
  frame.paragraph(
    @tui.Rect(row=3, col=0, width=4, height=1),
    @tui.Paragraph("no"),
  )
  frame.paragraph(
    @tui.Rect(row=-1, col=0, width=4, height=2),
    @tui.Paragraph("no"),
  )
  frame.paragraph(
    @tui.Rect(row=0, col=9, width=4, height=1),
    @tui.Paragraph("no"),
  )
  frame.paragraph(
    @tui.Rect(row=0, col=0, width=0, height=1),
    @tui.Paragraph("no"),
  )
  inspect(frame.to_text(), content="")
}

///|
test "paragraphs paints one paragraph per row and stops at the area's height" {
  let frame = @tui.Frame(width=8, height=4)
  let area = @tui.Rect(row=1, col=1, width=6, height=2)
  frame.paragraphs(area, [
    @tui.Paragraph("one"),
    @tui.Paragraph("two"),
    @tui.Paragraph("three"),
  ])
  inspect(
    frame.to_text(),
    content=(
      #|
      #| one
      #| two
      #|
    ),
  )
}

///|
test "fill replaces an area and ignores the part outside the frame" {
  let frame = @tui.Frame(width=5, height=3)
  frame.paragraphs(frame.area(), [
    @tui.Paragraph("#####"),
    @tui.Paragraph("#####"),
    @tui.Paragraph("#####"),
  ])
  frame.fill(
    @tui.Rect(row=1, col=1, width=10, height=10),
    style=Style(bg=Basic(Blue)),
  )
  inspect(
    frame.to_text(),
    content=(
      #|#####
      #|#
      #|#
    ),
  )
}

///|
test "a frame with no cells is valid" {
  let frame = @tui.Frame(width=0, height=-3)
  @debug.assert_eq(frame.width(), 0)
  @debug.assert_eq(frame.height(), 0)
  @debug.assert_eq(frame.area(), @tui.Rect(row=0, col=0, width=0, height=0))
  frame.paragraph(frame.area(), @tui.Paragraph("x"))
  frame.set_cursor(frame.area())
  inspect(frame.to_text(), content="")
}
