///|
/// One displayable grapheme with its UTF-16 span in the paragraph's text, its
/// width in columns, and its style.
priv struct Glyph {
  text : StringView
  start : Int32
  end : Int32
  width : Int32
  style : Style
}

///|
/// Cursor over the displayable graphemes of a slice of a `Paragraph`.
priv struct Glyphs {
  clusters : @text.Clusters
  runs : Array[StyleRun]
  mut offset : Int32
  mut run_index : Int32
}

///|
/// One laid-out visual row referencing a UTF-16 slice of its `Paragraph`.
priv struct VisualLine {
  paragraph : Paragraph
  start : Int32
  end : Int32
  width : Int32
  // Set when wrapping cut a paragraph short: what was dropped at the cut
  // (" " for a space break, "" for a mid-word break). `None` at a real
  // paragraph end, which copies as "\n".
  soft_break : String?
}

///|
fn is_control_code(code : Int32) -> Bool {
  code < 0x20 || (code >= 0x7f && code < 0xa0)
}

///|
fn is_printable_ascii_unit(unit : UInt16) -> Bool {
  let code = unit.to_int()
  code >= 0x20 && code < 0x7f
}

///|
fn is_printable_ascii(text : StringView) -> Bool {
  for i in 0..<text.length() {
    if !is_printable_ascii_unit(text[i]) {
      return false
    }
  }
  true
}

///|
/// Normalize inline text: replace line breaks (`\r\n`, `\n`, `\r`) with a
/// single space and drop other C0/C1 control characters.
fn sanitize_inline(text : StringView) -> String {
  let mut clean = true
  for i in 0..<text.length() {
    if is_control_code(text[i].to_int()) {
      clean = false
      break
    }
  }
  if clean {
    return text.to_owned()
  }
  let out = StringBuilder()
  let mut prev_cr = false
  for c in text {
    if c == '\r' {
      out.write_char(' ')
      prev_cr = true
    } else if c == '\n' {
      if !prev_cr {
        out.write_char(' ')
      }
      prev_cr = false
    } else {
      prev_cr = false
      if !is_control_code(c.to_int()) {
        out.write_char(c)
      }
    }
  }
  out.to_string()
}

///|
/// A run of inline text in one style.
///
/// Line breaks (`\r\n`, `\n`, `\r`) are replaced with a single space, and other
/// control characters are left out.
#derive(Eq, Debug)
pub struct Span {
  text : String
  style : Style
}

///|
/// Build an inline span. Without `style` the text is unstyled.
pub fn Span::Span(text : StringView, style~ : Style = Style()) -> Span {
  { text: sanitize_inline(text), style, }
}

///|
/// A contiguous slice of a paragraph's text up to UTF-16 offset `end`
/// (exclusive) sharing `style`.
#derive(Eq, Debug)
priv struct StyleRun {
  end : Int32
  style : Style
}

///|
fn push_style_run(runs : Array[StyleRun], end : Int32, style : Style) -> Unit {
  if runs.length() > 0 && runs[runs.length() - 1].style == style {
    runs[runs.length() - 1] = { end, style, }
  } else {
    runs.push({ end, style, })
  }
}

///|
/// Normalize `raw_text` and its `raw_runs` into displayable grapheme clusters
/// with coalesced style runs.
fn normalize_runs(
  raw_text : String,
  raw_runs : Array[StyleRun],
) -> (String, Array[StyleRun]) {
  let clean = StringBuilder()
  let clean_runs : Array[StyleRun] = []
  let mut raw_offset = 0
  let mut clean_end = 0
  let mut run_index = 0
  for cluster in @text.clusters(raw_text) {
    while run_index + 1 < raw_runs.length() &&
          raw_offset >= raw_runs[run_index].end {
      run_index += 1
    }
    if cluster.width > 0 && !cluster.is_control() {
      clean.write_view(cluster.text)
      clean_end += cluster.text.length()
      push_style_run(clean_runs, clean_end, raw_runs[run_index].style)
    }
    raw_offset += cluster.text.length()
  }
  (clean.to_string(), clean_runs)
}

///|
/// One logical paragraph of styled inline text, like HTML `<p>`.
///
/// Build a paragraph from a `String`, `StringView`, `Span`, or `Array[Span]`
/// via `Paragraph(value)` (anything implementing `ToParagraph`), and append
/// more runs with `push_text` and `push_span`. Line breaks inside a paragraph
/// are normalized to spaces rather than splitting paragraphs; pass multiple
/// `Paragraph`s to `Frame::paragraphs` for multi-paragraph text.
#derive(Eq, Debug)
struct Paragraph {
  mut text : String
  mut runs : Array[StyleRun]
}

///|
/// Values that can be converted into a `Paragraph`.
pub(open) trait ToParagraph {
  fn to_paragraph(Self) -> Paragraph
}

///|
fn paragraph_from_text(text : StringView, style : Style) -> Paragraph {
  if text.is_empty() {
    return { text: "", runs: [], }
  }
  if is_printable_ascii(text) {
    return { text: text.to_owned(), runs: [{ end: text.length(), style, }], }
  }
  let clean = StringBuilder()
  for cluster in @text.clusters(text) {
    if cluster.text is ("\r\n" | "\n" | "\r") {
      clean.write_char(' ')
    } else if cluster.width > 0 && !cluster.is_control() {
      clean.write_view(cluster.text)
    }
  }
  let clean_text = clean.to_string()
  if clean_text.is_empty() {
    { text: "", runs: [], }
  } else {
    { text: clean_text, runs: [{ end: clean_text.length(), style, }], }
  }
}

///|
fn paragraph_from_spans(spans : ArrayView[Span]) -> Paragraph {
  let raw = StringBuilder()
  let raw_runs : Array[StyleRun] = []
  let mut ascii = true
  let mut raw_end = 0
  for span in spans {
    if span.text.is_empty() {
      continue
    }
    if ascii && !is_printable_ascii(span.text) {
      ascii = false
    }
    raw.write_string(span.text)
    raw_end += span.text.length()
    push_style_run(raw_runs, raw_end, span.style)
  }
  let raw_text = raw.to_string()
  if ascii || raw_text.is_empty() {
    return { text: raw_text, runs: raw_runs, }
  }
  let (text, runs) = normalize_runs(raw_text, raw_runs)
  { text, runs, }
}

///|
pub impl ToParagraph for Paragraph with fn to_paragraph(self) {
  self
}

///|
pub impl ToParagraph for String with fn to_paragraph(self) {
  paragraph_from_text(self, Style())
}

///|
pub impl ToParagraph for StringView with fn to_paragraph(self) {
  paragraph_from_text(self, Style())
}

///|
pub impl ToParagraph for Span with fn to_paragraph(self) {
  paragraph_from_text(self.text, self.style)
}

///|
pub impl ToParagraph for Array[Span] with fn to_paragraph(self) {
  paragraph_from_spans(self)
}

///|
pub impl ToParagraph for ArrayView[Span] with fn to_paragraph(self) {
  paragraph_from_spans(self)
}

///|
/// Build a paragraph from any value implementing `ToParagraph` (`String`,
/// `StringView`, `Span`, `Array[Span]`, or `Paragraph`).
pub fn[T : ToParagraph] Paragraph::Paragraph(value : T) -> Paragraph {
  T::to_paragraph(value)
}

///|
/// Append a `Span` to the end of this paragraph.
pub fn Paragraph::push_span(self : Paragraph, span : Span) -> Unit {
  if span.text.is_empty() {
    return
  }
  let combined_text = self.text + span.text
  if (
      self.text.is_empty() ||
      is_printable_ascii_unit(self.text[self.text.length() - 1])
    ) &&
    is_printable_ascii(span.text) {
    self.text = combined_text
    push_style_run(self.runs, combined_text.length(), span.style)
    return
  }
  let raw_runs = self.runs.copy()
  push_style_run(raw_runs, combined_text.length(), span.style)
  let (text, runs) = normalize_runs(combined_text, raw_runs)
  self.text = text
  self.runs = runs
}

///|
/// Append inline text in `style` to the end of this paragraph.
pub fn Paragraph::push_text(
  self : Paragraph,
  text : StringView,
  style~ : Style = Style(),
) -> Unit {
  self.push_span(Span(text, style~))
}

///|
/// Start a cursor over the displayable graphemes of `self` in UTF-16 range
/// `start..<end`.
fn Paragraph::glyphs(
  self : Paragraph,
  start~ : Int32 = 0,
  end? : Int32,
) -> Glyphs {
  let end = end.unwrap_or(self.text.length())
  let mut run_index = 0
  while run_index + 1 < self.runs.length() && start >= self.runs[run_index].end {
    run_index += 1
  }
  {
    clusters: @text.clusters(self.text[start:end]),
    runs: self.runs,
    offset: start,
    run_index,
  }
}

///|
fn Glyphs::next(self : Glyphs) -> Glyph? {
  while self.clusters.next() is Some(cluster) {
    let start = self.offset
    let len = cluster.text.length()
    self.offset += len
    while self.run_index + 1 < self.runs.length() &&
          start >= self.runs[self.run_index].end {
      self.run_index += 1
    }
    let style = if self.run_index < self.runs.length() {
      self.runs[self.run_index].style
    } else {
      Style()
    }
    if cluster.width > 0 && !cluster.is_control() {
      return Some({
        text: cluster.text,
        start,
        end: start + len,
        width: cluster.width,
        style,
      })
    }
  }
  None
}

///|
fn Glyphs::iter(self : Glyphs) -> Iter[Glyph] {
  Iter(() => self.next())
}

///|
fn VisualLine::glyphs(self : VisualLine) -> Glyphs {
  self.paragraph.glyphs(start=self.start, end=self.end)
}

///|
fn VisualLine::glyph_count(self : VisualLine) -> Int32 {
  let mut count = 0
  for _ in self.glyphs() {
    count += 1
  }
  count
}

///|
/// Wrap `self` into visual lines no wider than `width` columns and append them
/// to `out`, in a single streaming pass over `self.glyphs()`.
fn Paragraph::wrap_into(
  self : Paragraph,
  width : Int32,
  out : Array[VisualLine],
) -> Unit {
  if width < 1 {
    return
  }
  // The current line is `self.text[start:end]`, `used` columns wide.
  // `space_start..<space_end` is the UTF-16 span of its last space (or
  // `space_start == -1`), and `space_width` is the width before that space.
  let mut start = 0
  let mut end = 0
  let mut used = 0
  let mut space_start = -1
  let mut space_end = 0
  let mut space_width = 0
  for glyph in self.glyphs() {
    if glyph.width > width {
      // Cannot fit on any line; leave it out rather than loop forever.
      if start == end {
        start = glyph.end
        end = glyph.end
      }
      continue
    }
    if used + glyph.width <= width {
      if glyph.text == " " {
        space_start = glyph.start
        space_end = glyph.end
        space_width = used
      }
      end = glyph.end
      used += glyph.width
      continue
    }
    // `glyph` does not fit: close the current line.
    if glyph.text == " " {
      out.push({
        paragraph: self,
        start,
        end,
        width: used,
        soft_break: Some(" "),
      })
      start = glyph.end
      end = glyph.end
      used = 0
      space_start = -1
      continue
    }
    if space_start >= 0 {
      out.push({
        paragraph: self,
        start,
        end: space_start,
        width: space_width,
        soft_break: Some(" "),
      })
      start = space_end
      used = used - space_width - 1
      space_start = -1
      if used + glyph.width <= width {
        end = glyph.end
        used += glyph.width
        continue
      }
    }
    out.push({ paragraph: self, start, end, width: used, soft_break: Some(""), })
    start = glyph.start
    end = glyph.end
    used = glyph.width
    space_start = -1
  }
  out.push({ paragraph: self, start, end, width: used, soft_break: None, })
}

///|
/// Lay `paragraphs` out into visual lines. Without `width`, each paragraph
/// becomes one line; with `width`, paragraphs wrap to at most `width` columns.
fn layout_paragraphs(
  paragraphs : ArrayView[Paragraph],
  width? : Int32,
) -> Array[VisualLine] {
  let lines : Array[VisualLine] = []
  match width {
    Some(width) => {
      if width < 1 {
        return []
      }
      for paragraph in paragraphs {
        paragraph.wrap_into(width, lines)
      }
    }
    None =>
      for paragraph in paragraphs {
        lines.push({
          paragraph,
          start: 0,
          end: paragraph.text.length(),
          width: paragraph.width(),
          soft_break: None,
        })
      }
  }
  lines
}

///|
/// The paragraph's natural display width in columns. Wide graphemes such as
/// CJK characters count as two.
pub fn Paragraph::width(self : Paragraph) -> Int32 {
  @text.width(self.text)
}

///|
/// The number of rows this paragraph takes when wrapped to `width` columns.
pub fn Paragraph::height(self : Paragraph, width~ : Int32) -> Int32 {
  let lines : Array[VisualLine] = []
  self.wrap_into(width, lines)
  lines.length()
}

///|
/// The paragraph's text without styles, as it would be displayed.
pub fn Paragraph::to_text(self : Paragraph) -> String {
  self.text
}
