///|
/// One screen cell.
///
/// `width` is the number of columns the grapheme occupies. A grapheme wider
/// than one column is stored in its leftmost cell; the columns it covers to the
/// right hold continuation cells with `width == 0` and empty text.
#derive(Eq)
priv struct Cell {
  text : String
  style : Style
  width : Int32
}

///|
let blank : Cell = { text: " ", style: Style(), width: 1, }

///|
/// Where the cursor is shown in a frame: a 0-based row and column.
#derive(Eq, Debug)
pub struct Cursor {
  row : Int32
  col : Int32
}

///|
/// A cursor position, for comparing with what `Frame::cursor` returns.
pub fn Cursor::Cursor(row~ : Int32, col~ : Int32) -> Cursor {
  { row, col, }
}

///|
/// One full picture of the screen: a grid of styled cells plus an optional
/// cursor.
///
/// A frame starts blank with the cursor hidden. Paint the whole picture into
/// it, then hand it to `Screen::draw`; there is no need to track what the
/// previous frame looked like.
///
/// Lay a frame out by splitting `area()` into smaller areas and painting into
/// those. Rows and columns are 0-based, and painting outside the frame is
/// clipped.
struct Frame {
  width : Int32
  height : Int32
  cells : Array[Cell]
  mut cursor : Cursor?
}

///|
/// Build a blank frame of `width` columns by `height` rows.
pub fn Frame::Frame(width~ : Int32, height~ : Int32) -> Frame {
  let width = width.max(0)
  let height = height.max(0)
  { width, height, cells: Array::make(width * height, blank), cursor: None, }
}

///|
/// The frame's width in columns.
pub fn Frame::width(self : Frame) -> Int32 {
  self.width
}

///|
/// The frame's height in rows.
pub fn Frame::height(self : Frame) -> Int32 {
  self.height
}

///|
fn Frame::cell(self : Frame, row : Int32, col : Int32) -> Cell {
  self.cells[row * self.width + col]
}

///|
/// Blank the cell at (`row`, `col`). If it is part of a wide grapheme, blank
/// the whole grapheme so no half of it is left behind.
fn Frame::clear_cell(self : Frame, row : Int32, col : Int32) -> Unit {
  let base = row * self.width
  let mut lead = col
  while lead > 0 && self.cells[base + lead].width == 0 {
    lead -= 1
  }
  let end = (lead + self.cells[base + lead].width.max(1)).min(self.width)
  for c in lead..<end {
    self.cells[base + c] = blank
  }
}

///|
/// Store a grapheme of `width` columns at (`row`, `col`). The caller checks
/// that all `width` columns are inside the frame.
fn Frame::put(
  self : Frame,
  row : Int32,
  col : Int32,
  text : String,
  style : Style,
  width : Int32,
) -> Unit {
  for c in col..<(col + width) {
    self.clear_cell(row, c)
  }
  let index = row * self.width + col
  self.cells[index] = { text, style, width, }
  for offset in 1..<width {
    self.cells[index + offset] = { text: "", style, width: 0, }
  }
}

///|
/// Paint `glyphs` on `row` from column `col`, touching only the columns in
/// `left..<right`, and return the column after the last glyph painted.
///
/// Painting stops at the first glyph that would cross `right`, so nothing is
/// ever shifted into the place of a glyph that was cut off. The caller checks
/// that `row` and the clip columns are inside the frame.
fn Frame::paint(
  self : Frame,
  row : Int32,
  col : Int32,
  glyphs : Glyphs,
  left~ : Int32,
  right~ : Int32,
  highlight? : (Int32, Int32),
) -> Int32 {
  let mut col = col
  let mut index = 0
  for glyph in glyphs {
    if col + glyph.width > right {
      break
    }
    if col >= left {
      let style = if highlight is Some((from, to)) &&
        index >= from &&
        index < to {
        { ..glyph.style, reverse: !glyph.style.reverse, }
      } else {
        glyph.style
      }
      self.put(row, col, glyph.text.to_owned(), style, glyph.width)
    }
    col += glyph.width
    index += 1
  }
  col
}

///|
/// The area covering the whole frame.
pub fn Frame::area(self : Frame) -> Rect {
  Rect(row=0, col=0, width=self.width, height=self.height)
}

///|
/// Where text sits horizontally when a row is narrower than its area.
#derive(Eq, Debug)
pub(all) enum Align {
  Left
  Center
  Right
}

///|
/// Paint `line` on the first row of `area`, aligned and clipped to it.
fn Frame::paint_line(
  self : Frame,
  area : Rect,
  line : VisualLine,
  align : Align,
  highlight? : (Int32, Int32),
) -> Unit {
  let visible = area.intersect(self.area())
  if visible.width == 0 || visible.height == 0 || visible.row != area.row {
    return
  }
  ignore(
    self.paint(
      area.row,
      line_start(area, line.width, align),
      line.glyphs(),
      left=visible.col,
      right=visible.col + visible.width,
      highlight?,
    ),
  )
}

///|
/// Paint one `paragraph` into `area`, clipped to it.
///
/// Without `wrap`, the paragraph is painted on the first row of `area` and cut
/// at the area's right edge. With `wrap=true`, it wraps to `area.width` columns
/// across the rows of `area`. `align` places rows narrower than `area`, and
/// `scroll` and `selection` work just as in `Frame::paragraphs`.
pub fn[T : ToParagraph] Frame::paragraph(
  self : Frame,
  area : Rect,
  paragraph : T,
  align~ : Align = Left,
  wrap~ : Bool = false,
  scroll? : Scroll,
  selection? : Selection,
) -> Unit {
  self.paragraphs(
    area,
    [T::to_paragraph(paragraph)],
    align~,
    wrap~,
    scroll?,
    selection?,
  )
}

///|
/// Paint `paragraphs` into `area`, stacked top to bottom and clipped to it.
///
/// Without `wrap`, each paragraph is painted on its own row and rows wider than
/// `area` are cut at the area's edge. With `wrap=true`, paragraphs wrap to
/// `area.width` columns before painting. Rows beyond `area.height` are not
/// painted, and `align` places rows narrower than `area`.
///
/// With `scroll`, the area is a window onto the laid-out rows: painting starts
/// at the scroll position instead of the first row. Drawing also updates
/// `scroll` with the row count and `area.height`, keeping the position within
/// the content.
///
/// With `selection`, the text of this area can be selected with the mouse. The
/// selected part is painted in reverse video, and drawing tells `selection`
/// what is on screen so it can turn mouse coordinates into text.
pub fn Frame::paragraphs(
  self : Frame,
  area : Rect,
  paragraphs : ArrayView[Paragraph],
  align~ : Align = Left,
  wrap~ : Bool = false,
  scroll? : Scroll,
  selection? : Selection,
) -> Unit {
  let lines = if wrap {
    layout_paragraphs(paragraphs, width=area.width)
  } else {
    layout_paragraphs(paragraphs)
  }
  let first = if scroll is Some(scroll) {
    scroll.fit(content=lines.length(), height=area.height)
  } else {
    0
  }
  if selection is Some(selection) {
    selection.record(area, lines, first~, align~, scroll~)
  }
  for index in 0..<(lines.length() - first).min(area.height) {
    let line = lines[first + index]
    let highlight = if selection is Some(selection) {
      selection.range_in(first + index, line.glyph_count())
    } else {
      None
    }
    self.paint_line(
      Rect(row=area.row + index, col=area.col, width=area.width, height=1),
      line,
      align,
      highlight?,
    )
  }
}

///|
/// Fill `area` with blank cells in `style`, replacing what was there. The part
/// of the area outside the frame is ignored.
pub fn Frame::fill(self : Frame, area : Rect, style~ : Style = Style()) -> Unit {
  let area = area.intersect(self.area())
  for row in area.row..<(area.row + area.height) {
    for col in area.col..<(area.col + area.width) {
      self.put(row, col, " ", style, 1)
    }
  }
}

///|
/// The style of the cell at (`row`, `col`), or the default style when that is
/// outside the frame. Like `to_text` and `cursor`, it is for tests of view
/// functions: it is how a test checks a color or a highlight.
pub fn Frame::style_at(self : Frame, row~ : Int32, col~ : Int32) -> Style {
  if row < 0 || row >= self.height || col < 0 || col >= self.width {
    Style()
  } else {
    self.cell(row, col).style
  }
}

///|
/// Where the frame shows the cursor, or `None` when it is hidden. Together
/// with `to_text` this is what a test of a view function can check.
pub fn Frame::cursor(self : Frame) -> Cursor? {
  self.cursor
}

///|
/// Show the terminal cursor in `area`, `row` rows down and `col` columns right
/// of its top-left corner. The position is kept inside the area and inside the
/// frame. A frame that never calls this leaves the cursor hidden.
pub fn Frame::set_cursor(
  self : Frame,
  area : Rect,
  row~ : Int32 = 0,
  col~ : Int32 = 0,
) -> Unit {
  let area = area.intersect(self.area())
  if area.width == 0 || area.height == 0 {
    return
  }
  self.cursor = Some({
    row: area.row + row.clamp(min=0, max=area.height - 1),
    col: area.col + col.clamp(min=0, max=area.width - 1),
  })
}

///|
/// The frame's text without styles: rows joined by newlines, trailing blanks
/// of each row dropped. Meant for snapshot tests of view functions.
pub fn Frame::to_text(self : Frame) -> String {
  let text = StringBuilder()
  for row in 0..<self.height {
    if row > 0 {
      text.write_char('\n')
    }
    let mut end = 0
    for col in 0..<self.width {
      let cell = self.cell(row, col)
      if cell.width > 0 && cell.text != " " {
        end = col + cell.width
      }
    }
    for col in 0..<end {
      text.write_string(self.cell(row, col).text)
    }
  }
  text.to_string()
}

///|
/// A copy of the top-left part of the frame that fits in `width` by `height`.
/// A wide grapheme cut by the right edge is replaced with blanks.
fn Frame::clipped(self : Frame, width~ : Int32, height~ : Int32) -> Frame {
  let frame = Frame(width=self.width.min(width), height=self.height.min(height))
  for row in 0..<frame.height {
    for col in 0..<frame.width {
      let cell = self.cell(row, col)
      if cell.width > 0 && col + cell.width <= frame.width {
        frame.put(row, col, cell.text, cell.style, cell.width)
      }
    }
  }
  if self.cursor is Some(cursor) {
    frame.set_cursor(frame.area(), row=cursor.row, col=cursor.col)
  }
  frame
}
