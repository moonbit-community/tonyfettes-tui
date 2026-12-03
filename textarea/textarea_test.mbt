///|
/// Draw `ta` into a frame of `width` by `height` and return the rows it shows,
/// with a `^` under the cursor on the row after the one it is on. Blank rows
/// below the text and the cursor are left out.
fn edited(
  ta : @textarea.TextArea,
  width~ : Int32 = 12,
  height~ : Int32 = 4,
) -> String {
  let frame = @tui.Frame(width~, height~)
  ta.draw(frame, frame.area())
  let rows = []
  for index, text in frame.to_text().split("\n") {
    rows.push(text.to_owned())
    if frame.cursor() is Some(cursor) && cursor.row == index {
      rows.push(" ".repeat(cursor.col) + "^")
    }
  }
  while rows.last() is Some("") {
    ignore(rows.pop())
  }
  rows.join("\n")
}

///|
fn key(
  code : @input.KeyCode,
  ctrl~ : Bool = false,
  alt~ : Bool = false,
  shift~ : Bool = false,
) -> @input.InputEvent {
  Key(
    @input.KeyEvent::KeyEvent(
      code,
      modifiers=@input.KeyModifiers::KeyModifiers(ctrl~, alt~, shift~),
    ),
  )
}

///|
/// A key event that types `text`.
fn typed(text : String) -> @input.InputEvent {
  Key(@input.KeyEvent::KeyEvent(Text, text~))
}

///|
fn click(row : Int32, col : Int32) -> @input.InputEvent {
  // Mouse events use 1-based terminal coordinates.
  Mouse(@input.MouseEvent::MouseEvent(Press(Left), row + 1, col + 1))
}

///|
fn wheel(
  direction : @input.MouseScroll,
  row : Int32,
  col : Int32,
) -> @input.InputEvent {
  Mouse(@input.MouseEvent::MouseEvent(Scroll(direction), row + 1, col + 1))
}

///|
test "typing inserts at the cursor" {
  let ta = @textarea.TextArea()
  assert_true(ta.is_empty())
  @debug.assert_eq(ta.line_count(), 1)
  assert_true(ta.input(typed("h")))
  assert_true(ta.input(typed("i")))
  inspect(
    edited(ta),
    content=(
      #|hi
      #|  ^
    ),
  )
  ta.move_left()
  ta.insert("ell")
  inspect(
    edited(ta),
    content=(
      #|helli
      #|    ^
    ),
  )
  inspect(
    ta.text(),
    content=(
      #|helli
    ),
  )
  assert_true(!ta.is_empty())
}

///|
test "paste inserts text and focus/unknown events are unused" {
  let ta = @textarea.TextArea(text="ab")
  ta.move_left()
  assert_true(ta.input(Paste("1\r\n2")))
  inspect(
    ta.text(),
    content=(
      #|a1
      #|2b
    ),
  )
  @debug.assert_eq(ta.line_count(), 2)
  @debug.assert_eq(ta.position(), @textarea.Position(line=1, col=1))
  assert_true(!ta.input(FocusIn))
  assert_true(!ta.input(FocusOut))
  assert_true(!ta.input(Unknown(b"x")))
}

///|
test "moving and deleting go by grapheme, so a wide one is a single step" {
  let ta = @textarea.TextArea(text="a你b")
  ta.move_left()
  ta.move_left()
  inspect(
    edited(ta),
    content=(
      #|a你b
      #| ^
    ),
  )
  ta.delete_after()
  inspect(
    edited(ta),
    content=(
      #|ab
      #| ^
    ),
  )
  ta.delete_before()
  inspect(
    edited(ta),
    content=(
      #|b
      #|^
    ),
  )
  // Nothing happens at either end.
  ta.delete_before()
  ta.move_left()
  ta.move_right()
  ta.move_right()
  ta.delete_after()
  inspect(
    ta.text(),
    content=(
      #|b
    ),
  )
}

///|
test "word movement and deletion" {
  let ta = @textarea.TextArea(text="foo bar_baz  你好 qux")
  ta.move_word_left()
  inspect(
    edited(ta, width=30),
    content=(
      #|foo bar_baz  你好 qux
      #|                  ^
    ),
  )
  ta.move_word_left()
  ta.move_word_left()
  inspect(
    edited(ta, width=30),
    content=(
      #|foo bar_baz  你好 qux
      #|    ^
    ),
  )
  ta.move_word_right()
  inspect(
    edited(ta, width=30),
    content=(
      #|foo bar_baz  你好 qux
      #|           ^
    ),
  )
  ta.delete_word_before()
  inspect(
    edited(ta, width=30),
    content=(
      #|foo   你好 qux
      #|    ^
    ),
  )
  ta.move_home()
  ta.delete_word_before()
  inspect(
    ta.text(),
    content=(
      #|foo   你好 qux
    ),
  )
}

///|
test "home, end and kills work on the line between line breaks" {
  let ta = @textarea.TextArea(text="first\nsecond line\nthird")
  @debug.assert_eq(ta.line_count(), 3)
  ta.move_up() |> ignore
  ta.move_home()
  for _ in 0..<6 {
    ta.move_right()
  }
  inspect(
    edited(ta, width=20),
    content=(
      #|first
      #|second line
      #|      ^
      #|third
    ),
  )
  ta.kill_after()
  inspect(
    edited(ta, width=20),
    content=(
      #|first
      #|second
      #|      ^
      #|third
    ),
  )
  // At the end of a line, kill_after joins the next line.
  ta.kill_after()
  @debug.assert_eq(ta.line_count(), 2)
  inspect(
    edited(ta, width=20),
    content=(
      #|first
      #|secondthird
      #|      ^
    ),
  )
  ta.kill_before()
  inspect(
    edited(ta, width=20),
    content=(
      #|first
      #|third
      #|^
    ),
  )
  ta.move_end()
  inspect(
    edited(ta, width=20),
    content=(
      #|first
      #|third
      #|     ^
    ),
  )
}

///|
test "long lines wrap, leaving the last column for the cursor" {
  let ta = @textarea.TextArea(text="abcdefghij")
  // Width 6 holds five glyphs per row.
  inspect(
    edited(ta, width=6),
    content=(
      #|abcde
      #|fghij
      #|     ^
    ),
  )
  @debug.assert_eq(ta.height(width=6), 2)
  @debug.assert_eq(ta.height(width=6, max=1), 1)
  @debug.assert_eq(ta.height(width=11), 1)
  @debug.assert_eq(ta.height(width=10), 2)
  // A wide glyph that does not fit moves to the next row whole.
  let wide = @textarea.TextArea(text="abcd你好")
  inspect(
    edited(wide, width=6),
    content=(
      #|abcd
      #|你好
      #|    ^
    ),
  )
}

///|
test "at a wrap point the cursor is shown at the start of the next row" {
  let ta = @textarea.TextArea(text="abcdefgh")
  for _ in 0..<3 {
    ta.move_left()
  }
  // Index 5 is both the end of "abcde" and the start of "fgh".
  inspect(
    edited(ta, width=6),
    content=(
      #|abcde
      #|fgh
      #|^
    ),
  )
}

///|
test "up and down keep their column through shorter rows" {
  let ta = @textarea.TextArea(text="a long first line\nxy\nanother long line")
  ignore(edited(ta, width=30))
  ta.move_home()
  for _ in 0..<9 {
    ta.move_right()
  }
  inspect(
    edited(ta, width=30),
    content=(
      #|a long first line
      #|xy
      #|another long line
      #|         ^
    ),
  )
  assert_true(ta.move_up())
  inspect(
    edited(ta, width=30),
    content=(
      #|a long first line
      #|xy
      #|  ^
      #|another long line
    ),
  )
  assert_true(ta.move_up())
  inspect(
    edited(ta, width=30),
    content=(
      #|a long first line
      #|         ^
      #|xy
      #|another long line
    ),
  )
  // Already on the first row: nothing moves, and the caller is told.
  assert_true(!ta.move_up())
  assert_true(ta.move_down())
  assert_true(ta.move_down())
  inspect(
    edited(ta, width=30),
    content=(
      #|a long first line
      #|xy
      #|another long line
      #|         ^
    ),
  )
  assert_true(!ta.move_down())
}

///|
test "up and down move between the rows of one wrapped line" {
  let ta = @textarea.TextArea(text="abcdefghijklm")
  ignore(edited(ta, width=6))
  // Rows: "abcde", "fghij", "klm". The cursor starts after "m".
  assert_true(ta.move_up())
  inspect(
    edited(ta, width=6),
    content=(
      #|abcde
      #|fghij
      #|   ^
      #|klm
    ),
  )
  assert_true(ta.move_up())
  inspect(
    edited(ta, width=6),
    content=(
      #|abcde
      #|   ^
      #|fghij
      #|klm
    ),
  )
  ta.move_end()
  ignore(edited(ta, width=6))
  ta.move_left()
  ta.move_left()
  ta.move_left()
  ignore(edited(ta, width=6))
  ta.move_right()
  ta.move_right()
  ta.move_right()
  // From the end of "klm" (column 3), up lands in column 3 of "fghij".
  assert_true(ta.move_up())
  inspect(
    edited(ta, width=6),
    content=(
      #|abcde
      #|fghij
      #|   ^
      #|klm
    ),
  )
}

///|
test "moving up onto a full wrapped row stays on that row" {
  let ta = @textarea.TextArea(text="abcdefghij\nxxxxx")
  // Rows: "abcde", "fghij", "xxxxx". The cursor starts at column 5.
  ignore(edited(ta, width=6))
  assert_true(ta.move_up())
  // "fghij" ends at a line break, so its end is a place of its own.
  inspect(
    edited(ta, width=6),
    content=(
      #|abcde
      #|fghij
      #|     ^
      #|xxxxx
    ),
  )
  assert_true(ta.move_up())
  // The end of "abcde" is where "fghij" starts and where the cursor would be
  // shown, so it stops one glyph short instead of appearing not to move.
  inspect(
    edited(ta, width=6),
    content=(
      #|abcde
      #|    ^
      #|fghij
      #|xxxxx
    ),
  )
  // Coming back down returns to column 5.
  assert_true(ta.move_down())
  assert_true(ta.move_down())
  inspect(
    edited(ta, width=6),
    content=(
      #|abcde
      #|fghij
      #|xxxxx
      #|     ^
    ),
  )
}

///|
test "the view scrolls to keep the cursor row visible" {
  let ta = @textarea.TextArea(text="one\ntwo\nthree\nfour\nfive")
  inspect(
    edited(ta, height=2),
    content=(
      #|four
      #|five
      #|    ^
    ),
  )
  for _ in 0..<3 {
    ignore(ta.move_up())
  }
  inspect(
    edited(ta, height=2),
    content=(
      #|two
      #|   ^
      #|three
    ),
  )
  ignore(ta.move_down())
  // Still in view: no scrolling.
  inspect(
    edited(ta, height=2),
    content=(
      #|two
      #|three
      #|    ^
    ),
  )
  ignore(ta.move_down())
  inspect(
    edited(ta, height=2),
    content=(
      #|three
      #|four
      #|    ^
    ),
  )
  // Deleting text scrolls back rather than leaving blank rows at the bottom.
  ta.set_text("one\ntwo")
  inspect(
    edited(ta, height=2),
    content=(
      #|one
      #|two
      #|   ^
    ),
  )
}

///|
test "scroll_by and mouse wheel scroll without moving the cursor" {
  let ta = @textarea.TextArea(text="l1\nl2\nl3\nl4\nl5\nl6")
  let frame = @tui.Frame(width=10, height=2)
  ta.draw(frame, frame.area(), line_numbers=@tui.Style())
  inspect(
    frame.to_text(),
    content=(
      #| 5 l5
      #| 6 l6
    ),
  )
  @debug.assert_eq(ta.position(), @textarea.Position(line=5, col=2))
  // Wheel up over the gutter scrolls 3 rows up, hiding the off-screen cursor.
  assert_true(ta.input(wheel(Up, 0, 1)))
  @debug.assert_eq(ta.position(), @textarea.Position(line=5, col=2))
  let scrolled = @tui.Frame(width=10, height=2)
  ta.draw(scrolled, scrolled.area(), line_numbers=@tui.Style())
  inspect(
    scrolled.to_text(),
    content=(
      #| 2 l2
      #| 3 l3
    ),
  )
  @debug.assert_eq(scrolled.cursor(), None)
  // Scrolling up again reaches the top; a third wheel up has nowhere to go.
  assert_true(ta.input(wheel(Up, 0, 4)))
  assert_true(!ta.input(wheel(Up, 0, 4)))
  let at_top = @tui.Frame(width=10, height=2)
  ta.draw(at_top, at_top.area(), line_numbers=@tui.Style())
  inspect(
    at_top.to_text(),
    content=(
      #| 1 l1
      #| 2 l2
    ),
  )
  // Clicking in the scrolled view places the cursor on the visible line.
  assert_true(ta.input(click(1, 4)))
  @debug.assert_eq(ta.position(), @textarea.Position(line=1, col=1))
  // scroll_by clamps past the end so one step up moves immediately.
  ta.scroll_by(100)
  let at_bottom = @tui.Frame(width=10, height=2)
  ta.draw(at_bottom, at_bottom.area(), line_numbers=@tui.Style())
  inspect(
    at_bottom.to_text(),
    content=(
      #| 5 l5
      #| 6 l6
    ),
  )
  ta.scroll_by(-1)
  let up_one = @tui.Frame(width=10, height=2)
  ta.draw(up_one, up_one.area(), line_numbers=@tui.Style())
  inspect(
    up_one.to_text(),
    content=(
      #| 4 l4
      #| 5 l5
    ),
  )
  // Editing brings the viewport back to the cursor.
  ta.insert("!")
  let after_edit = @tui.Frame(width=10, height=2)
  ta.draw(after_edit, after_edit.area(), line_numbers=@tui.Style())
  inspect(
    after_edit.to_text(),
    content=(
      #| 2 l!2
      #| 3 l3
    ),
  )
  @debug.assert_eq(after_edit.cursor(), Some(@tui.Cursor(row=0, col=5)))
}

///|
test "inserted text keeps line breaks and drops other control characters" {
  let ta = @textarea.TextArea()
  ta.insert("a\r\nb\rc\td\u{1b}[0me")
  inspect(
    ta.text(),
    content=(
      #|a
      #|b
      #|c    d[0me
    ),
  )
  @debug.assert_eq(ta.line_count(), 3)
  inspect(
    edited(ta, width=20),
    content=(
      #|a
      #|b
      #|c    d[0me
      #|          ^
    ),
  )
}

///|
test "set_text and clear replace the text" {
  let ta = @textarea.TextArea(text="old text\nline 2")
  @debug.assert_eq(ta.line_count(), 2)
  ta.move_home()
  ta.set_text("new")
  @debug.assert_eq(ta.line_count(), 1)
  inspect(
    edited(ta),
    content=(
      #|new
      #|   ^
    ),
  )
  ta.clear()
  assert_true(ta.is_empty())
  @debug.assert_eq(ta.line_count(), 1)
  inspect(
    edited(ta),
    content=(
      #|
      #|^
    ),
  )
}

///|
test "key bindings" {
  let ta = @textarea.TextArea(text="hello world")
  assert_true(ta.input(key(Char('a'), ctrl=true)))
  assert_true(ta.input(key(Right)))
  assert_true(ta.input(key(Char('f'), ctrl=true)))
  inspect(
    edited(ta),
    content=(
      #|hello world
      #|  ^
    ),
  )
  assert_true(ta.input(key(Right, alt=true)))
  assert_true(ta.input(key(Char('f'), alt=true)))
  inspect(
    edited(ta),
    content=(
      #|hello world
      #|           ^
    ),
  )
  assert_true(ta.input(key(Char('b'), alt=true)))
  assert_true(ta.input(key(Char('k'), ctrl=true)))
  inspect(
    edited(ta),
    content=(
      #|hello
      #|      ^
    ),
  )
  assert_true(ta.input(key(Backspace)))
  assert_true(ta.input(key(Char('w'), ctrl=true)))
  inspect(
    edited(ta),
    content=(
      #|
      #|^
    ),
  )
  assert_true(ta.input(typed("x")))
  assert_true(ta.input(key(Enter, shift=true)))
  assert_true(ta.input(key(Char('j'), ctrl=true)))
  assert_true(ta.input(typed("y")))
  inspect(
    ta.text(),
    content=(
      #|x
      #|
      #|y
    ),
  )
  assert_true(ta.input(key(Up)))
  assert_true(ta.input(key(Char('p'), ctrl=true)))
  assert_true(ta.input(key(End)))
  assert_true(ta.input(key(Char('u'), ctrl=true)))
  assert_true(ta.input(key(Delete)))
  inspect(
    ta.text(),
    content=(
      #|
      #|y
    ),
  )
}

///|
test "moving to the start and end of the whole text" {
  let ta = @textarea.TextArea(text="first\nsecond\nthird")
  ta.move_to_start()
  inspect(
    edited(ta),
    content=(
      #|first
      #|^
      #|second
      #|third
    ),
  )
  ta.move_to_end()
  inspect(
    edited(ta),
    content=(
      #|first
      #|second
      #|third
      #|     ^
    ),
  )
  assert_true(ta.input(key(Home, ctrl=true)))
  ta.insert(">")
  assert_true(ta.input(key(End, ctrl=true)))
  ta.insert("<")
  inspect(
    ta.text(),
    content=(
      #|>first
      #|second
      #|third<
    ),
  )
}

///|
test "keys the text area has no use for are reported unused" {
  let ta = @textarea.TextArea(text="ab")
  // Plain Enter is the application's to interpret.
  assert_true(!ta.input(key(Enter)))
  // Nothing to delete, nowhere to go.
  assert_true(!ta.input(key(Delete)))
  assert_true(!ta.input(key(Char('d'), ctrl=true)))
  assert_true(!ta.input(key(Up)))
  assert_true(!ta.input(key(Down)))
  ta.move_home()
  assert_true(!ta.input(key(Backspace)))
  assert_true(!ta.input(key(Char('h'), ctrl=true)))
  // Chords and keys without text.
  assert_true(!ta.input(key(Char('x'), ctrl=true)))
  assert_true(!ta.input(key(Char('x'), alt=true)))
  assert_true(!ta.input(key(F1)))
  assert_true(!ta.input(key(Escape)))
  assert_true(
    !ta.input(Key(@input.KeyEvent::KeyEvent(Char('a'), kind=Release, text="a"))),
  )
  inspect(
    ta.text(),
    content=(
      #|ab
    ),
  )
}

///|
test "draw paints the visible rows into the area it is given" {
  let ta = @textarea.TextArea(text="one\ntwo\nthree")
  let frame = @tui.Frame(width=8, height=4)
  ta.draw(frame, @tui.Rect(row=1, col=2, width=5, height=2))
  inspect(
    frame.to_text(),
    content=(
      #|
      #|  thre
      #|  e
      #|
    ),
  )
  // Without focus the text is the same; only the cursor is left out, which a
  // frame's text does not show either way.
  let unfocused = @tui.Frame(width=8, height=4)
  ta.draw(unfocused, @tui.Rect(row=1, col=2, width=5, height=2), focused=false)
  @debug.assert_eq(unfocused.to_text(), frame.to_text())
  // An area with no room draws nothing and does not fail.
  ta.draw(frame, @tui.Rect(row=0, col=0, width=0, height=0))
}

///|
test "position is the cursor's line and column in the text" {
  let ta = @textarea.TextArea(text="ab\n你好c\n")
  @debug.assert_eq(ta.position(), @textarea.Position(line=2, col=0))
  ignore(ta.move_up())
  ta.move_end()
  // Columns are display columns: the two wide graphemes count for four.
  @debug.assert_eq(ta.position(), @textarea.Position(line=1, col=5))
  ta.move_to_start()
  @debug.assert_eq(ta.position(), @textarea.Position(line=0, col=0))
  // The position is in the text, not on screen: wrapping does not change it.
  let long = @textarea.TextArea(text="abcdefghij")
  ignore(edited(long, width=6))
  @debug.assert_eq(long.position(), @textarea.Position(line=0, col=10))
}

///|
test "line numbers take a column on the left and number only first rows" {
  let ta = @textarea.TextArea(text="one\nabcdefghij\nthree")
  let frame = @tui.Frame(width=10, height=5)
  let dim = @tui.Style(fg=Basic(BrightBlack))
  ta.draw(frame, frame.area(), line_numbers=dim)
  // One digit of numbers plus a column on each side leaves seven columns of
  // text, so six glyphs per row.
  inspect(
    frame.to_text(),
    content=(
      #| 1 one
      #| 2 abcdef
      #|   ghij
      #| 3 three
      #|
    ),
  )
  @debug.assert_eq(frame.cursor(), Some(@tui.Cursor(row=3, col=8)))
  @debug.assert_eq(frame.style_at(row=1, col=1), dim)
  @debug.assert_eq(frame.style_at(row=1, col=3), @tui.Style())
}

///|
test "the number column widens with the number of lines" {
  let ta = @textarea.TextArea(text="\n\n\n\n\n\n\n\n\nten\neleven")
  ta.move_to_start()
  let frame = @tui.Frame(width=12, height=2)
  ta.draw(frame, frame.area(), line_numbers=@tui.Style())
  inspect(
    frame.to_text(),
    content=(
      #|  1
      #|  2
    ),
  )
  @debug.assert_eq(frame.cursor(), Some(@tui.Cursor(row=0, col=4)))
}

///|
/// Build decorations for the tests: every digit in `text` styled in red.
fn digits_red(text : String) -> Array[@textarea.Decoration] {
  let red = @tui.Style(fg=Basic(Red))
  let out = []
  for i in 0..<text.length() {
    let u = text[i].to_int()
    if u >= '0'.to_int() && u <= '9'.to_int() {
      out.push(@textarea.Decoration(start=i, end=i + 1, style=red))
    }
  }
  out
}

///|
test "decorations style each glyph across wraps, wide graphemes, and lines" {
  let red = @tui.Style(fg=Basic(Red))
  let ta = @textarea.TextArea(text="a1你2bcde345\nx9")
  let syntax = ta.create_decorations()
  syntax.set(digits_red(ta.text()))
  let frame = @tui.Frame(width=8, height=3)
  ta.draw(frame, frame.area())
  inspect(
    frame.to_text(),
    content=(
      #|a1你2bc
      #|de345
      #|x9
    ),
  )
  // Row 0: "a", "1", the wide grapheme over two cells, "2".
  @debug.assert_eq(frame.style_at(row=0, col=0), @tui.Style())
  @debug.assert_eq(frame.style_at(row=0, col=1), red)
  @debug.assert_eq(frame.style_at(row=0, col=2), @tui.Style())
  @debug.assert_eq(frame.style_at(row=0, col=3), @tui.Style())
  @debug.assert_eq(frame.style_at(row=0, col=4), red)
  // Row 1 continues the same line: its styles carry on where row 0 stopped.
  @debug.assert_eq(frame.style_at(row=1, col=1), @tui.Style())
  @debug.assert_eq(frame.style_at(row=1, col=2), red)
  @debug.assert_eq(frame.style_at(row=1, col=4), red)
  // The next line is highlighted by the same document-offset decoration list.
  @debug.assert_eq(frame.style_at(row=2, col=0), @tui.Style())
  @debug.assert_eq(frame.style_at(row=2, col=1), red)
}

///|
test "decorations are laid over the text area's own style" {
  let base = @tui.Style(fg=Basic(White), bg=Basic(Blue))
  let ta = @textarea.TextArea(text="a1")
  let syntax = ta.create_decorations()
  syntax.set(digits_red(ta.text()))
  let frame = @tui.Frame(width=6, height=2)
  ta.draw(frame, frame.area(), style=base)
  // Unstyled glyphs keep the base colors; a decoration replaces only what it
  // sets, so the background stays.
  @debug.assert_eq(frame.style_at(row=0, col=0), base)
  @debug.assert_eq(
    frame.style_at(row=0, col=1),
    @tui.Style(fg=Basic(Red), bg=Basic(Blue)),
  )
  // The area behind the text has the base style too, to its full size.
  @debug.assert_eq(frame.style_at(row=0, col=5), base)
  @debug.assert_eq(frame.style_at(row=1, col=0), base)
}

///|
test "multiple decoration collections layer in creation order and clear independently" {
  let fg_red = @tui.Style(fg=Basic(Red))
  let bg_yellow = @tui.Style(bg=Basic(Yellow))
  let fg_green = @tui.Style(fg=Basic(Green))
  let ta = @textarea.TextArea(text="ab\ncd")
  let syntax = ta.create_decorations()
  let search = ta.create_decorations()
  // A single decoration can span across a newline.
  syntax.set([@textarea.Decoration(start=1, end=4, style=fg_red)])
  search.set([
    @textarea.Decoration(start=0, end=2, style=bg_yellow),
    @textarea.Decoration(start=3, end=4, style=fg_green),
  ])
  let frame = @tui.Frame(width=6, height=2)
  ta.draw(frame, frame.area())
  // Row 0: "a" gets search bg, "b" gets syntax fg + search bg.
  @debug.assert_eq(frame.style_at(row=0, col=0), bg_yellow)
  @debug.assert_eq(
    frame.style_at(row=0, col=1),
    @tui.Style(fg=Basic(Red), bg=Basic(Yellow)),
  )
  // Row 1: "c" gets syntax fg from cross-line decoration, "c" is at UTF-16 offset 3 so search overrides fg to green.
  @debug.assert_eq(frame.style_at(row=1, col=0), fg_green)
  @debug.assert_eq(frame.style_at(row=1, col=1), @tui.Style())
  // Clearing search leaves syntax intact.
  search.clear()
  let after_clear = @tui.Frame(width=6, height=2)
  ta.draw(after_clear, after_clear.area())
  @debug.assert_eq(after_clear.style_at(row=0, col=0), @tui.Style())
  @debug.assert_eq(after_clear.style_at(row=0, col=1), fg_red)
  @debug.assert_eq(after_clear.style_at(row=1, col=0), fg_red)
}

///|
test "edits shift decoration ranges and increment version, set_text clears them" {
  let red = @tui.Style(fg=Basic(Red))
  let ta = @textarea.TextArea(text="let x = 1")
  let v0 = ta.version()
  let syntax = ta.create_decorations()
  // "let" is 0..<3, "1" is 8..<9.
  syntax.set([
    @textarea.Decoration(start=0, end=3, style=red),
    @textarea.Decoration(start=8, end=9, style=red),
  ])
  // Moving the cursor does not bump version.
  ta.move_to_start()
  @debug.assert_eq(ta.version(), v0)
  // Inserting two spaces at the start shifts both decorations right by 2.
  ta.insert("  ")
  assert_true(ta.version() > v0)
  let frame = @tui.Frame(width=12, height=1)
  ta.draw(frame, frame.area())
  inspect(frame.to_text(), content="  let x = 1")
  @debug.assert_eq(frame.style_at(row=0, col=0), @tui.Style())
  @debug.assert_eq(frame.style_at(row=0, col=2), red)
  @debug.assert_eq(frame.style_at(row=0, col=4), red)
  @debug.assert_eq(frame.style_at(row=0, col=5), @tui.Style())
  @debug.assert_eq(frame.style_at(row=0, col=10), red)
  // Inserting right at the end of "let" (col 5) does not extend "let"'s style.
  ignore(ta.move_right())
  ignore(ta.move_right())
  ignore(ta.move_right())
  ta.insert("!")
  let after_end_insert = @tui.Frame(width=14, height=1)
  ta.draw(after_end_insert, after_end_insert.area())
  inspect(after_end_insert.to_text(), content="  let! x = 1")
  @debug.assert_eq(after_end_insert.style_at(row=0, col=4), red)
  @debug.assert_eq(after_end_insert.style_at(row=0, col=5), @tui.Style())
  @debug.assert_eq(after_end_insert.style_at(row=0, col=11), red)
  // set_text clears all layers while keeping the collection usable.
  ta.set_text("ab")
  let cleared = @tui.Frame(width=6, height=1)
  ta.draw(cleared, cleared.area())
  @debug.assert_eq(cleared.style_at(row=0, col=0), @tui.Style())
  syntax.set([@textarea.Decoration(start=0, end=1, style=red)])
  let reattached = @tui.Frame(width=6, height=1)
  ta.draw(reattached, reattached.area())
  @debug.assert_eq(reattached.style_at(row=0, col=0), red)
  @debug.assert_eq(reattached.style_at(row=0, col=1), @tui.Style())
}

///|
test "current_line styles every row of the cursor's line, full width" {
  let shade = @tui.Style(bg=Basic(BrightBlack))
  let ta = @textarea.TextArea(text="one\nabcdefghij\nthree")
  ignore(ta.move_up())
  let frame = @tui.Frame(width=8, height=4)
  ta.draw(frame, frame.area(), current_line=shade)
  inspect(
    frame.to_text(),
    content=(
      #|one
      #|abcdefg
      #|hij
      #|three
    ),
  )
  // Both rows of the wrapped line, including the cells past the text.
  @debug.assert_eq(frame.style_at(row=1, col=0), shade)
  @debug.assert_eq(frame.style_at(row=1, col=7), shade)
  @debug.assert_eq(frame.style_at(row=2, col=0), shade)
  @debug.assert_eq(frame.style_at(row=2, col=7), shade)
  // The other lines are untouched.
  @debug.assert_eq(frame.style_at(row=0, col=0), @tui.Style())
  @debug.assert_eq(frame.style_at(row=3, col=0), @tui.Style())
}

///|
test "a click moves the cursor to the glyph under it" {
  let ta = @textarea.TextArea(text="hello\n你好世界\nlast")
  let frame = @tui.Frame(width=20, height=6)
  let area = @tui.Rect(row=1, col=2, width=12, height=4)
  ta.draw(frame, area)
  assert_true(ta.input(click(1, 5)))
  @debug.assert_eq(ta.position(), @textarea.Position(line=0, col=3))
  // The right half of a wide grapheme puts the cursor before that grapheme.
  assert_true(ta.input(click(2, 5)))
  @debug.assert_eq(ta.position(), @textarea.Position(line=1, col=2))
  // Past the end of a row is the end of that row.
  assert_true(ta.input(click(1, 13)))
  @debug.assert_eq(ta.position(), @textarea.Position(line=0, col=5))
  // Below the last row of text is the last row.
  assert_true(ta.input(click(4, 3)))
  @debug.assert_eq(ta.position(), @textarea.Position(line=2, col=1))
}

///|
test "clicks outside the text and other mouse events are not used" {
  let ta = @textarea.TextArea(text="hello")
  let frame = @tui.Frame(width=20, height=6)
  ta.draw(frame, @tui.Rect(row=1, col=2, width=12, height=4))
  assert_true(!ta.input(click(0, 5)))
  assert_true(!ta.input(click(1, 1)))
  assert_true(!ta.input(click(5, 5)))
  assert_true(!ta.input(click(1, 14)))
  assert_true(
    !ta.input(Mouse(@input.MouseEvent::MouseEvent(Release(Left), 2, 4))),
  )
  assert_true(
    !ta.input(Mouse(@input.MouseEvent::MouseEvent(Press(Right), 2, 4))),
  )
  // Single-line text has nothing to scroll, so wheel is unused too.
  assert_true(!ta.input(wheel(Up, 1, 3)))
  assert_true(!ta.input(wheel(Down, 1, 3)))
  // Wheel outside the area is unused even when scrollable.
  let tall = @textarea.TextArea(text="1\n2\n3\n4\n5")
  tall.draw(frame, @tui.Rect(row=1, col=2, width=12, height=2))
  assert_true(!tall.input(wheel(Up, 0, 3)))
  @debug.assert_eq(ta.position(), @textarea.Position(line=0, col=5))
  // Before the first draw there is nowhere to click.
  assert_true(!@textarea.TextArea(text="x").input(click(0, 0)))
}

///|
test "a click accounts for the number column and for scrolling" {
  let ta = @textarea.TextArea(text="l1\nl2\nl3\nl4\nl5")
  let frame = @tui.Frame(width=10, height=2)
  ta.draw(frame, frame.area(), line_numbers=@tui.Style())
  // Scrolled to the end: the two rows show lines 4 and 5, and the text
  // starts after the three-column number area.
  inspect(
    frame.to_text(),
    content=(
      #| 4 l4
      #| 5 l5
    ),
  )
  assert_true(ta.input(click(0, 4)))
  @debug.assert_eq(ta.position(), @textarea.Position(line=3, col=1))
  // The number column itself is not the text.
  assert_true(!ta.input(click(0, 1)))
}

///|
test "a combining mark typed after a letter joins it" {
  let ta = @textarea.TextArea()
  ta.insert("e")
  // U+0301 COMBINING ACUTE ACCENT: no width of its own.
  ta.insert("\u{301}")
  ta.insert("x")
  inspect(ta.text(), content="e\u{301}x")
  // Two glyphs: the accented letter, then "x".
  @debug.assert_eq(ta.position(), @textarea.Position(line=0, col=2))
  ta.move_left()
  ta.move_left()
  @debug.assert_eq(ta.position(), @textarea.Position(line=0, col=0))
  // Deleting takes the letter and its accent together.
  ta.delete_after()
  inspect(ta.text(), content="x")
}

///|
test "the cursor stays out of a glyph that forms across an insertion" {
  // "e" then combining acute join into one grapheme cluster, one column wide.
  // Inserting the combining mark after "e" in "ex" leaves the cursor after the
  // cluster.
  let after = @textarea.TextArea(text="ex")
  after.move_left()
  after.insert("\u{301}")
  inspect(after.text(), content="e\u{301}x")
  @debug.assert_eq(after.position(), @textarea.Position(line=0, col=1))
  // Inserting "e" before the combining mark forms the same cluster around the
  // cursor, which cannot sit inside it and goes before it.
  let before = @textarea.TextArea(text="\u{301}x")
  before.move_home()
  before.insert("e")
  inspect(before.text(), content="e\u{301}x")
  @debug.assert_eq(before.position(), @textarea.Position(line=0, col=0))
}

///|
test "joining lines can join glyphs across the old line break" {
  let ta = @textarea.TextArea(text="e\n\u{301}")
  ta.move_to_start()
  ta.move_end()
  ta.delete_after()
  inspect(ta.text(), content="e\u{301}")
  @debug.assert_eq(ta.position(), @textarea.Position(line=0, col=0))
  // One glyph is left, so one step reaches the end.
  ta.move_right()
  @debug.assert_eq(ta.position(), @textarea.Position(line=0, col=1))
}
