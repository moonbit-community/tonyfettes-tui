///|
/// A cursor position in the text: 0-based `line` and 0-based display column
/// `col` within that line. Lines are separated by line breaks, however they
/// wrap.
#derive(Eq, Debug)
pub struct Position {
  line : Int32
  col : Int32
}

///|
/// Build a cursor position at 0-based `line` and display column `col`.
pub fn Position::Position(line~ : Int32, col~ : Int32) -> Position {
  { line, col, }
}

///|
/// A style overlay on a UTF-16 code-unit range `start..<end` of
/// `TextArea::text()`.
#derive(Eq, Debug)
pub struct Decoration {
  start : Int32
  end : Int32
  style : @tui.Style
}

///|
/// Build a decoration covering UTF-16 code units `start..<end` of the text
/// area's text.
pub fn Decoration::Decoration(
  start~ : Int32,
  end~ : Int32,
  style~ : @tui.Style,
) -> Decoration {
  { start, end, style, }
}

///|
/// A managed layer of decorations attached to a `TextArea`, created with
/// `TextArea::create_decorations`.
///
/// Later collections paint over earlier ones, so a search-match layer created
/// after a syntax-highlight layer always sits on top. Edits shift decoration
/// ranges automatically; `TextArea::set_text` and `TextArea::clear` clear every
/// collection while keeping the handles valid.
struct Decorations {
  mut items : Array[Decoration]
}

///|
/// Replace all decorations in this collection. Empty or inverted ranges
/// (`start >= end`) are ignored.
pub fn Decorations::set(
  self : Decorations,
  decorations : ArrayView[Decoration],
) -> Unit {
  let valid : Array[Decoration] = []
  for decoration in decorations {
    if decoration.start < decoration.end {
      valid.push(decoration)
    }
  }
  self.items = valid
}

///|
/// Remove all decorations in this collection.
pub fn Decorations::clear(self : Decorations) -> Unit {
  self.items = []
}

///|
/// Adjust a decoration layer's UTF-16 ranges after replacing
/// `edit_from..<edit_to` with `inserted_len` code units.
fn shift_decorations(
  layer : Decorations,
  edit_from : Int32,
  edit_to : Int32,
  inserted_len : Int32,
) -> Unit {
  if layer.items.is_empty() {
    return
  }
  let delta = inserted_len - (edit_to - edit_from)
  let next : Array[Decoration] = []
  for item in layer.items {
    let start = if item.start >= edit_to {
      item.start + delta
    } else if item.start > edit_from {
      edit_from + inserted_len
    } else {
      item.start
    }
    let end = if item.end <= edit_from {
      item.end
    } else if item.end >= edit_to {
      item.end + delta
    } else {
      edit_from
    }
    if start < end {
      next.push({ start, end, style: item.style, })
    }
  }
  layer.items = next
}

///|
/// A multi-line text input: the text being edited and the cursor in it.
///
/// Keep one `TextArea` in your state per input box. Draw it with `draw`, pass
/// it terminal input events with `input`, and read the result with `text`. Long
/// lines wrap to the width of the area it is drawn in, and when there are more
/// rows than the area is tall it scrolls to keep the cursor in view.
///
/// The text area does not decide what Enter means: `input` leaves a plain Enter
/// unhandled so the application can submit, and inserts a line break on
/// Shift+Enter, Alt+Enter, or Ctrl+J.
struct TextArea {
  // The text as graphemes. A line break is a glyph with the text "\n" and no
  // width.
  mut glyphs : Array[Glyph]
  // Number of logical lines (1 + count of "\n" glyphs).
  mut lines : Int32
  // The cursor sits before `glyphs[cursor]`; `glyphs.length()` is the end.
  mut cursor : Int32
  // The column vertical movement tries to stay in, kept across consecutive
  // up/down moves so passing through a short row does not lose it.
  mut goal : Int32?
  // The width of the text area it was last drawn in, or 0 before the first
  // draw. Vertical movement needs it to know where rows wrap.
  mut width : Int32
  // The first visible row, when there are more rows than the area is tall.
  mut top : Int32
  // Whether `draw` should scroll to keep the cursor row visible. Cleared by
  // explicit scrolling (`scroll_by` or mouse wheel) and restored on cursor
  // movement or text edits.
  mut follow_cursor : Bool
  // The whole area last passed to `draw` (including any line-number gutter),
  // which wheel scrolling refers to.
  mut outer_area : @tui.Rect
  // Where the text itself was last drawn, which mouse clicks refer to.
  mut area : @tui.Rect
  // Incremented whenever the text changes, so callers can cache derived data
  // such as syntax highlights.
  mut version : Int32
  // Decoration layers in bottom-to-top paint order.
  decorations : Array[Decorations]
}

///|
/// One grapheme of the text and its width in columns.
priv struct Glyph {
  text : String
  width : Int32
}

///|
let newline : Glyph = { text: "\n", width: 0, }

///|
/// Number of rows scrolled per mouse wheel tick.
const WheelStep : Int32 = 3

///|
/// `text` as the text area keeps it: line breaks are "\n", tabs become four
/// spaces, and other control characters are removed, since they could not be
/// shown as text.
fn clean(text : StringView) -> String {
  let cleaned = StringBuilder()
  for rest = text {
    match rest {
      ['\r', '\n', .. tail] => {
        cleaned.write_char('\n')
        continue tail
      }
      ['\r', .. tail] => {
        cleaned.write_char('\n')
        continue tail
      }
      ['\t', .. tail] => {
        cleaned.write_string("    ")
        continue tail
      }
      // "\n" is the only control character kept.
      ['\n' | '\u{20}'..<='\u{7e}' | '\u{a0}'..<='\u{10ffff}' as c, .. tail] => {
        cleaned.write_char(c)
        continue tail
      }
      // Anything left is an unshowable control character.
      [_, .. tail] => continue tail
      [] => break
    }
  }
  cleaned.to_string()
}

///|
/// Cut cleaned text into glyphs. Every character ends up in some glyph, so
/// the glyphs always add up to the text.
fn glyphs_of(text : String) -> Array[Glyph] {
  let glyphs = []
  for index, part in text.split("\n") {
    if index > 0 {
      glyphs.push(newline)
    }
    for cluster in @text.clusters(part) {
      glyphs.push({ text: cluster.text.to_owned(), width: cluster.width, })
    }
  }
  glyphs
}

///|
/// Count newline glyphs in `glyphs`.
fn count_newlines(glyphs : ArrayView[Glyph]) -> Int32 {
  let mut count = 0
  for glyph in glyphs {
    if glyph.text == "\n" {
      count += 1
    }
  }
  count
}

///|
/// Build a text area holding `text`, with the cursor at the end.
pub fn TextArea::TextArea(text~ : StringView = "") -> TextArea {
  let glyphs = glyphs_of(clean(text))
  let empty = @tui.Rect(row=0, col=0, width=0, height=0)
  {
    glyphs,
    lines: 1 + count_newlines(glyphs),
    cursor: glyphs.length(),
    goal: None,
    width: 0,
    top: 0,
    follow_cursor: true,
    outer_area: empty,
    area: empty,
    version: 0,
    decorations: [],
  }
}

///|
/// Create a decoration layer attached to this text area. Later layers paint
/// over earlier ones.
pub fn TextArea::create_decorations(self : TextArea) -> Decorations {
  let layer = Decorations::{ items: [], }
  self.decorations.push(layer)
  layer
}

///|
/// Monotonically increasing revision of the text. Changes on every edit,
/// `set_text`, or `clear`, so callers can skip recomputing highlights when
/// only the cursor or scroll position moved.
pub fn TextArea::version(self : TextArea) -> Int32 {
  self.version
}

///|
/// The text being edited. Lines are separated by "\n".
pub fn TextArea::text(self : TextArea) -> String {
  let text = StringBuilder()
  for glyph in self.glyphs {
    text.write_string(glyph.text)
  }
  text.to_string()
}

///|
/// Whether there is no text.
pub fn TextArea::is_empty(self : TextArea) -> Bool {
  self.glyphs.is_empty()
}

///|
/// Number of lines in the text (separated by "\n"). Always at least 1.
pub fn TextArea::line_count(self : TextArea) -> Int32 {
  self.lines
}

///|
/// Replace the text and put the cursor at the end.
pub fn TextArea::set_text(self : TextArea, text : StringView) -> Unit {
  let glyphs = glyphs_of(clean(text))
  self.glyphs = glyphs
  self.lines = 1 + count_newlines(glyphs)
  self.cursor = self.glyphs.length()
  self.goal = None
  self.top = 0
  self.follow_cursor = true
  self.version += 1
  for layer in self.decorations {
    layer.clear()
  }
}

///|
/// Remove all text.
pub fn TextArea::clear(self : TextArea) -> Unit {
  self.set_text("")
}

///|
/// How many glyphs on each side of an edit are cut again with it, to begin
/// with. See `TextArea::splice`.
const Context : Int32 = 8

///|
/// Replace the glyphs in `from..<to` with `text`, which is already clean, and
/// put the cursor after it.
///
/// What counts as one glyph depends on its neighbours: a combining mark joins
/// the letter before it, and regional indicators or ZWJ sequences join into one
/// cluster. So the text around the change is cut into glyphs again, and the
/// cursor is placed by counting characters rather than glyphs. If that count
/// falls inside a glyph that formed across the edit, the cursor goes before
/// that glyph.
///
/// Cutting a whole line again would make every keystroke cost as much as the
/// line is long. Instead a window of a few glyphs on each side of the change
/// is cut again. The result is used when it leaves the glyphs at both edges of
/// the window as they were, which means the change did not reach that far;
/// otherwise the window is widened, up to the whole line.
fn TextArea::splice(
  self : TextArea,
  from : Int32,
  to : Int32,
  text : String,
) -> Unit {
  let mut line_start = from
  while line_start > 0 && self.glyphs[line_start - 1].text != "\n" {
    line_start -= 1
  }
  let mut line_end = to
  while line_end < self.glyphs.length() && self.glyphs[line_end].text != "\n" {
    line_end += 1
  }
  let mut context = Context
  for ;; {
    let start = (from - context).max(line_start)
    let end = (to + context).min(line_end)
    let changed = StringBuilder()
    for glyph in self.glyphs[start:from] {
      changed.write_string(glyph.text)
    }
    changed.write_string(text)
    let target = changed.to_string().length()
    for glyph in self.glyphs[to:end] {
      changed.write_string(glyph.text)
    }
    let glyphs = glyphs_of(changed.to_string())
    // An edge is settled when it is the edge of the line, or when the glyph
    // next to it came out the same as before.
    let left_settled = start == line_start ||
      (glyphs is [first, ..] && first.text == self.glyphs[start].text)
    let right_settled = end == line_end ||
      (glyphs is [.., last] && last.text == self.glyphs[end - 1].text)
    if !left_settled || !right_settled {
      context = context * 4
      continue
    }
    let mut index = 0
    let mut length = 0
    while index < glyphs.length() &&
          length + glyphs[index].text.length() <= target {
      length += glyphs[index].text.length()
      index += 1
    }
    let has_decorations = self.decorations
      .iter()
      .any(layer => !layer.items.is_empty())
    if has_decorations {
      let mut edit_from = 0
      for glyph in self.glyphs[:from] {
        edit_from += glyph.text.length()
      }
      let mut deleted_len = 0
      for glyph in self.glyphs[from:to] {
        deleted_len += glyph.text.length()
      }
      let edit_to = edit_from + deleted_len
      for layer in self.decorations {
        shift_decorations(layer, edit_from, edit_to, text.length())
      }
    }
    self.lines = self.lines -
      count_newlines(self.glyphs[start:end]) +
      count_newlines(glyphs)
    self.glyphs = [..self.glyphs[:start], ..glyphs, ..self.glyphs[end:]]
    self.cursor = start + index
    self.goal = None
    self.follow_cursor = true
    self.version += 1
    break
  }
}

///|
/// Insert `text` at the cursor, as typing or pasting it would. It may contain
/// line breaks.
pub fn TextArea::insert(self : TextArea, text : StringView) -> Unit {
  self.splice(self.cursor, self.cursor, clean(text))
}

///|
/// Remove the glyphs in `from..<to` and leave the cursor where they were.
fn TextArea::remove(self : TextArea, from : Int32, to : Int32) -> Unit {
  self.splice(from, to, "")
}

///|
/// The index where the cursor's line starts: just after the previous line
/// break, or the start of the text.
fn TextArea::line_start(self : TextArea) -> Int32 {
  let mut index = self.cursor
  while index > 0 && self.glyphs[index - 1].text != "\n" {
    index -= 1
  }
  index
}

///|
/// The index where the cursor's line ends: at the next line break, or the end
/// of the text.
fn TextArea::line_end(self : TextArea) -> Int32 {
  let mut index = self.cursor
  while index < self.glyphs.length() && self.glyphs[index].text != "\n" {
    index += 1
  }
  index
}

///|
/// Whether a grapheme is part of a word: a letter, a digit, an underscore, or
/// anything outside ASCII, which covers CJK text.
fn is_word(grapheme : StringView) -> Bool {
  for c in grapheme {
    let code = c.to_int()
    if code >= 0x80 ||
      c == '_' ||
      (c >= '0' && c <= '9') ||
      (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') {
      return true
    }
  }
  false
}

///|
/// The index of the start of the word before the cursor.
fn TextArea::word_start(self : TextArea) -> Int32 {
  let mut index = self.cursor
  while index > 0 && !is_word(self.glyphs[index - 1].text) {
    index -= 1
  }
  while index > 0 && is_word(self.glyphs[index - 1].text) {
    index -= 1
  }
  index
}

///|
/// The index of the end of the word after the cursor.
fn TextArea::word_end(self : TextArea) -> Int32 {
  let length = self.glyphs.length()
  let mut index = self.cursor
  while index < length && !is_word(self.glyphs[index].text) {
    index += 1
  }
  while index < length && is_word(self.glyphs[index].text) {
    index += 1
  }
  index
}

///|
fn TextArea::move_to(self : TextArea, index : Int32) -> Unit {
  self.cursor = index.clamp(min=0, max=self.glyphs.length())
  self.goal = None
  self.follow_cursor = true
}

///|
/// Move the cursor one grapheme left.
pub fn TextArea::move_left(self : TextArea) -> Unit {
  self.move_to(self.cursor - 1)
}

///|
/// Move the cursor one grapheme right.
pub fn TextArea::move_right(self : TextArea) -> Unit {
  self.move_to(self.cursor + 1)
}

///|
/// Move the cursor to the start of the word before it.
pub fn TextArea::move_word_left(self : TextArea) -> Unit {
  self.move_to(self.word_start())
}

///|
/// Move the cursor to the end of the word after it.
pub fn TextArea::move_word_right(self : TextArea) -> Unit {
  self.move_to(self.word_end())
}

///|
/// Move the cursor to the start of its line. A line here is the text between
/// line breaks, however many rows it wraps to.
pub fn TextArea::move_home(self : TextArea) -> Unit {
  self.move_to(self.line_start())
}

///|
/// Move the cursor to the end of its line.
pub fn TextArea::move_end(self : TextArea) -> Unit {
  self.move_to(self.line_end())
}

///|
/// Move the cursor to the very start of the text.
pub fn TextArea::move_to_start(self : TextArea) -> Unit {
  self.move_to(0)
}

///|
/// Move the cursor to the very end of the text.
pub fn TextArea::move_to_end(self : TextArea) -> Unit {
  self.move_to(self.glyphs.length())
}

///|
/// Delete the grapheme before the cursor.
pub fn TextArea::delete_before(self : TextArea) -> Unit {
  if self.cursor > 0 {
    self.remove(self.cursor - 1, self.cursor)
  }
}

///|
/// Delete the grapheme after the cursor.
pub fn TextArea::delete_after(self : TextArea) -> Unit {
  if self.cursor < self.glyphs.length() {
    self.remove(self.cursor, self.cursor + 1)
  }
}

///|
/// Delete from the start of the word before the cursor up to the cursor.
pub fn TextArea::delete_word_before(self : TextArea) -> Unit {
  self.remove(self.word_start(), self.cursor)
}

///|
/// Delete from the start of the line up to the cursor.
pub fn TextArea::kill_before(self : TextArea) -> Unit {
  self.remove(self.line_start(), self.cursor)
}

///|
/// Delete from the cursor to the end of the line. At the end of a line it
/// deletes the line break instead, joining the next line onto this one.
pub fn TextArea::kill_after(self : TextArea) -> Unit {
  let end = self.line_end()
  if end == self.cursor {
    self.delete_after()
  } else {
    self.remove(self.cursor, end)
  }
}

///|
/// One row of the laid-out text: the glyphs `start..<end`. `line` is the
/// 0-based line of the text it belongs to, and `first` whether it is that
/// line's first row rather than a continuation after a wrap.
priv struct Row {
  start : Int32
  end : Int32
  line : Int32
  first : Bool
}

///|
/// The rows the text occupies at `width` columns. A row ends at a line break,
/// which belongs to neither row, or where the next glyph would not fit. There
/// is always at least one row.
///
/// Rows hold one column less than `width`, so the cursor always has a cell to
/// sit in after the last glyph of a full row. A `width` below one means
/// unknown: nothing wraps.
fn TextArea::rows(self : TextArea, width : Int32) -> Array[Row] {
  let limit = (width - 1).max(1)
  let rows = []
  let mut start = 0
  let mut used = 0
  let mut line = 0
  let mut first = true
  for index, glyph in self.glyphs {
    if glyph.text == "\n" {
      rows.push(Row::{ start, end: index, line, first, })
      start = index + 1
      used = 0
      line += 1
      first = true
      continue
    }
    if width > 0 && used + glyph.width > limit && index > start {
      rows.push(Row::{ start, end: index, line, first, })
      start = index
      used = 0
      first = false
    }
    used += glyph.width
  }
  rows.push(Row::{ start, end: self.glyphs.length(), line, first, })
  rows
}

///|
/// The row holding the cursor. Where a line wraps, the same index is the end
/// of one row and the start of the next; the cursor is shown on the next.
fn TextArea::cursor_row(self : TextArea, rows : Array[Row]) -> Int32 {
  let mut row = 0
  for index, candidate in rows {
    if candidate.start <= self.cursor {
      row = index
    }
  }
  row
}

///|
/// The display column of glyph index `index` within the row starting at
/// `start`.
fn TextArea::column(self : TextArea, start : Int32, index : Int32) -> Int32 {
  let mut column = 0
  for glyph in self.glyphs[start:index] {
    column += glyph.width
  }
  column
}

///|
/// The glyph index in row `target` that is closest to display column
/// `column` without passing it.
fn TextArea::index_at(
  self : TextArea,
  rows : Array[Row],
  target : Int32,
  column : Int32,
) -> Int32 {
  let row = rows[target]
  let mut index = row.start
  let mut used = 0
  while index < row.end && used + self.glyphs[index].width <= column {
    used += self.glyphs[index].width
    index += 1
  }
  // The end of a wrapped row is also the start of the next one, where the
  // cursor would be shown. Stop one glyph short to stay on the target row.
  let wraps = target + 1 < rows.length() && rows[target + 1].start == row.end
  if wraps && index == row.end && row.end > row.start {
    row.end - 1
  } else {
    index
  }
}

///|
/// Move the cursor `delta` rows down (negative for up), staying as close as it
/// can to the column it started from. Returns whether it moved; it does not
/// when that would leave the text.
fn TextArea::move_rows(self : TextArea, delta : Int32) -> Bool {
  let rows = self.rows(self.width)
  let row = self.cursor_row(rows)
  let target = row + delta
  if target < 0 || target >= rows.length() {
    return false
  }
  let goal = self.goal.unwrap_or(self.column(rows[row].start, self.cursor))
  self.cursor = self.index_at(rows, target, goal)
  self.goal = Some(goal)
  self.follow_cursor = true
  true
}

///|
/// Move the cursor up one row. Returns `false` when it is already on the first
/// row, which an application can use to recall history instead.
pub fn TextArea::move_up(self : TextArea) -> Bool {
  self.move_rows(-1)
}

///|
/// Move the cursor down one row. Returns `false` when it is already on the
/// last row.
pub fn TextArea::move_down(self : TextArea) -> Bool {
  self.move_rows(1)
}

///|
/// Scroll the viewport by `delta` rows (negative to scroll up, positive to
/// scroll down) without moving the cursor. The viewport stays scrolled until
/// the cursor moves or the text is edited.
pub fn TextArea::scroll_by(self : TextArea, delta : Int32) -> Unit {
  if delta == 0 {
    return
  }
  self.follow_cursor = false
  if self.area.height > 0 {
    let rows = self.rows(self.width)
    let max_top = (rows.length() - self.area.height).max(0)
    self.top = (self.top + delta).clamp(min=0, max=max_top)
  } else {
    self.top = (self.top + delta).max(0)
  }
}

///|
/// Where the cursor is in the text: its 0-based line, and its 0-based column
/// within that line counted in display columns. Lines here are the ones
/// separated by line breaks, however they wrap.
pub fn TextArea::position(self : TextArea) -> Position {
  let mut line = 0
  for glyph in self.glyphs[:self.cursor] {
    if glyph.text == "\n" {
      line += 1
    }
  }
  { line, col: self.column(self.line_start(), self.cursor), }
}

///|
/// How many rows the text takes when drawn `width` columns wide, at most
/// `max`. Use it to size the text area before splitting the layout.
pub fn TextArea::height(self : TextArea, width~ : Int32, max? : Int32) -> Int32 {
  let rows = self.rows(width).length()
  if max is Some(max) {
    rows.min(max.max(1))
  } else {
    rows
  }
}

///|
/// Apply a mouse event to the text area and report whether it was used.
fn TextArea::handle_mouse(self : TextArea, event : @input.MouseEvent) -> Bool {
  // Mouse events use 1-based terminal coordinates.
  let screen_row = event.row - 1
  let screen_col = event.col - 1
  match event.kind {
    Press(Left) => {
      let row = screen_row - self.area.row
      let col = screen_col - self.area.col
      guard row >= 0 &&
        row < self.area.height &&
        col >= 0 &&
        col < self.area.width else {
        return false
      }
      let rows = self.rows(self.width)
      let target = (self.top + row).min(rows.length() - 1)
      self.cursor = self.index_at(rows, target, col)
      self.goal = None
      self.follow_cursor = true
      true
    }
    Scroll(Up | Down as direction) => {
      let row = screen_row - self.outer_area.row
      let col = screen_col - self.outer_area.col
      guard row >= 0 &&
        row < self.outer_area.height &&
        col >= 0 &&
        col < self.outer_area.width else {
        return false
      }
      let before = self.top
      let delta = match direction {
        Up => -WheelStep
        Down => WheelStep
        _ => 0
      }
      self.scroll_by(delta)
      self.top != before
    }
    _ => false
  }
}

///|
/// Apply a key press to the text area and report whether it was used.
fn TextArea::handle_key(self : TextArea, key : @input.KeyEvent) -> Bool {
  if key.kind is Release {
    return false
  }
  let ctrl = key.modifiers.ctrl()
  let alt = key.modifiers.alt()
  let length = self.glyphs.length()
  match key.code {
    Enter if key.modifiers.shift() || alt => self.insert("\n")
    Enter => return false
    Char('j') if ctrl => self.insert("\n")
    Left if ctrl || alt => self.move_word_left()
    Right if ctrl || alt => self.move_word_right()
    Char('b') if alt => self.move_word_left()
    Char('f') if alt => self.move_word_right()
    Left => self.move_left()
    Right => self.move_right()
    Char('b') if ctrl => self.move_left()
    Char('f') if ctrl => self.move_right()
    Home if ctrl => self.move_to_start()
    End if ctrl => self.move_to_end()
    Home => self.move_home()
    End => self.move_end()
    Char('a') if ctrl => self.move_home()
    Char('e') if ctrl => self.move_end()
    Up => return self.move_up()
    Down => return self.move_down()
    Char('p') if ctrl => return self.move_up()
    Char('n') if ctrl => return self.move_down()
    Backspace if alt => self.delete_word_before()
    Char('w') if ctrl => self.delete_word_before()
    Backspace => {
      if self.cursor == 0 {
        return false
      }
      self.delete_before()
    }
    Char('h') if ctrl => {
      if self.cursor == 0 {
        return false
      }
      self.delete_before()
    }
    Delete => {
      if self.cursor == length {
        return false
      }
      self.delete_after()
    }
    Char('d') if ctrl => {
      if self.cursor == length {
        return false
      }
      self.delete_after()
    }
    Char('u') if ctrl => self.kill_before()
    Char('k') if ctrl => self.kill_after()
    _ => {
      // Ctrl and Alt chords that reach here are not text.
      guard !ctrl && !alt && key.text is Some(text) else { return false }
      self.insert(text)
    }
  }
  true
}

///|
/// Apply a terminal input event (`Key`, `Mouse`, or `Paste`) to the text area
/// and report whether it was used.
///
/// Key bindings are the usual ones for a terminal input:
///
/// - Text is inserted. Shift+Enter, Alt+Enter, and Ctrl+J insert a line break.
/// - Left/Right or Ctrl+B/Ctrl+F move by one; Alt or Ctrl with Left/Right, or
///   Alt+B/Alt+F, move by a word.
/// - Home/End or Ctrl+A/Ctrl+E move to the start or end of the line;
///   Ctrl+Home/Ctrl+End move to the start or end of the text.
/// - Up/Down or Ctrl+P/Ctrl+N move between rows.
/// - Backspace or Ctrl+H, and Delete or Ctrl+D, delete one grapheme.
/// - Ctrl+W or Alt+Backspace deletes the word before the cursor; Ctrl+U and
///   Ctrl+K delete to the start or end of the line.
///
/// Mouse events:
///
/// - Pressing the left button on the text, where it was last drawn, moves the
///   cursor there. A press below the last row goes to the last row.
/// - Scrolling the wheel up or down over the text area scrolls the viewport
///   without moving the cursor, reporting `false` when already at the limit.
///
/// Paste events insert the pasted text at the cursor.
///
/// An event is reported unused, with nothing changed, when the text area has
/// no meaning for it or cannot act on it: a plain Enter, Up on the first row,
/// Down on the last, deleting where there is nothing to delete, or mouse
/// events outside the drawn area. That leaves the application free to submit,
/// recall history, scroll another region, or quit.
pub fn TextArea::input(self : TextArea, event : @input.InputEvent) -> Bool {
  match event {
    Key(key) => self.handle_key(key)
    Mouse(mouse) => self.handle_mouse(mouse)
    Paste(text) => {
      self.insert(text)
      true
    }
    _ => false
  }
}

///|
/// `over` laid on top of `base`: its colors where it sets them, and its
/// attributes in addition to the ones `base` has.
fn merge(base : @tui.Style, over : @tui.Style) -> @tui.Style {
  Style(
    fg=if over.fg == Default { base.fg } else { over.fg },
    bg=if over.bg == Default { base.bg } else { over.bg },
    bold=base.bold || over.bold,
    italic=base.italic || over.italic,
    underline=base.underline || over.underline,
    reverse=base.reverse || over.reverse,
  )
}

///|
/// First index `i` in `0..<count` whose glyph ends after `offset`
/// (`starts[i + 1] > offset`), or `count` if none.
fn first_glyph_after(
  starts : Array[Int32],
  count : Int32,
  offset : Int32,
) -> Int32 {
  let mut lo = 0
  let mut hi = count
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if starts[mid + 1] <= offset {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
/// Compute the combined decoration style for every glyph in
/// `vis_start..<vis_end`, applying layers in creation order.
fn TextArea::visible_styles(
  self : TextArea,
  vis_start : Int32,
  vis_end : Int32,
) -> Array[@tui.Style]? {
  if !self.decorations.iter().any(layer => !layer.items.is_empty()) {
    return None
  }
  let count = vis_end - vis_start
  let mut offset = 0
  for glyph in self.glyphs[:vis_start] {
    offset += glyph.text.length()
  }
  let vis_utf16_start = offset
  let starts : Array[Int32] = Array(capacity=count + 1)
  starts.push(offset)
  for glyph in self.glyphs[vis_start:vis_end] {
    offset += glyph.text.length()
    starts.push(offset)
  }
  let vis_utf16_end = offset
  let styles = Array::make(count, @tui.Style())
  for layer in self.decorations {
    for item in layer.items {
      if item.end <= vis_utf16_start || item.start >= vis_utf16_end {
        continue
      }
      let mut g = first_glyph_after(starts, count, item.start)
      while g < count && starts[g] < item.end {
        styles[g] = merge(styles[g], item.style)
        g += 1
      }
    }
  }
  Some(styles)
}

///|
/// How many decimal digits `n` has.
fn digits(n : Int32) -> Int32 {
  let mut count = 1
  let mut rest = n / 10
  while rest > 0 {
    count += 1
    rest = rest / 10
  }
  count
}

///|
/// Bring the cursor's row into a window `height` rows tall by scrolling just
/// far enough, without leaving blank rows at the bottom when the text got
/// shorter. Returns the cursor's row among `rows`.
fn TextArea::scroll_to_cursor(
  self : TextArea,
  rows : Array[Row],
  height : Int32,
) -> Int32 {
  let cursor_row = self.cursor_row(rows)
  let top = self.top.clamp(min=(cursor_row - height + 1).max(0), max=cursor_row)
  self.top = top.clamp(min=0, max=(rows.length() - height).max(0))
  cursor_row
}

///|
/// Draw the text area in `area` of `frame`: its text, wrapped to the area's
/// width, and the cursor.
///
/// When the text has more rows than the area is tall, the rows around the
/// cursor are shown (unless scrolled away with `scroll_by` or the mouse wheel).
/// Drawing records where the text is, which is what up and down movement and
/// mouse events use.
///
/// - `style` is the style of the text and of the area behind it.
/// - `focused=false` draws the text without placing the cursor.
/// - `line_numbers` shows a column of line numbers in that style on the left.
///   Rows that continue a wrapped line have no number.
/// - `current_line` is laid over `style` on the rows of the line the cursor
///   is on, typically to give them a different background.
///
/// Any `Decorations` created with `create_decorations` are overlaid in
/// creation order on top of `style` and `current_line`.
pub fn TextArea::draw(
  self : TextArea,
  frame : @tui.Frame,
  area : @tui.Rect,
  style~ : @tui.Style = Style(),
  focused~ : Bool = true,
  line_numbers? : @tui.Style,
  current_line? : @tui.Style,
) -> Unit {
  let gutter = if line_numbers is Some(_) { digits(self.lines) + 2 } else { 0 }
  guard @tui.Layout::horizontal([Length(gutter), Fill(1)]).split(area)
    is [numbers, text] else {
    return
  }
  self.width = text.width
  self.outer_area = area
  self.area = text
  if text.width == 0 || text.height == 0 {
    return
  }
  frame.fill(text, style~)
  if line_numbers is Some(number_style) {
    frame.fill(numbers, style=number_style)
  }
  let rows = self.rows(text.width)
  let cursor_row = if self.follow_cursor {
    self.scroll_to_cursor(rows, text.height)
  } else {
    self.top = self.top.clamp(min=0, max=(rows.length() - text.height).max(0))
    self.cursor_row(rows)
  }
  let cursor_line = rows[cursor_row].line
  let first_row = self.top
  let last_row = (self.top + text.height).min(rows.length())
  let vis_start = if first_row < last_row { rows[first_row].start } else { 0 }
  let vis_end = if first_row < last_row { rows[last_row - 1].end } else { 0 }
  let styles = self.visible_styles(vis_start, vis_end)
  for index in first_row..<last_row {
    let row = rows[index]
    let screen_row = text.row + index - self.top
    let row_area = @tui.Rect(
      row=screen_row,
      col=text.col,
      width=text.width,
      height=1,
    )
    let base = if current_line is Some(current) && row.line == cursor_line {
      let base = merge(style, current)
      frame.fill(row_area, style=base)
      base
    } else {
      style
    }
    if line_numbers is Some(number_style) && row.first {
      // One blank column separates the numbers from the text.
      frame.paragraph(
        @tui.Rect(
          row=screen_row,
          col=numbers.col,
          width=numbers.width - 1,
          height=1,
        ),
        @tui.Paragraph([Span("\{row.line + 1}", style=number_style)]),
        align=Right,
      )
    }
    // Paint the row as runs of glyphs that share a style.
    let paragraph = @tui.Paragraph([])
    let run = StringBuilder()
    let mut run_style = base
    for at in row.start..<row.end {
      let glyph_style = if styles is Some(styles) {
        merge(base, styles[at - vis_start])
      } else {
        base
      }
      if glyph_style != run_style && !run.is_empty() {
        paragraph.push_text(run.to_string(), style=run_style)
        run.reset()
      }
      run_style = glyph_style
      run.write_string(self.glyphs[at].text)
    }
    if !run.is_empty() {
      paragraph.push_text(run.to_string(), style=run_style)
    }
    frame.paragraph(row_area, paragraph)
  }
  if focused && cursor_row >= first_row && cursor_row < last_row {
    frame.set_cursor(
      text,
      row=cursor_row - self.top,
      col=self.column(rows[cursor_row].start, self.cursor),
    )
  }
}
