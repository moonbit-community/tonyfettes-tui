///|
/// One extended grapheme cluster and its display width in terminal columns.
#derive(Eq, Debug)
pub struct Cluster {
  text : StringView
  width : Int32
}

///|
/// Whether `c` is a C0 or C1 control character.
fn is_control_char(c : Char) -> Bool {
  let code = c.to_int()
  code < 0x20 || (code >= 0x7f && code < 0xa0)
}

///|
/// Whether `text` contains a C0 or C1 control character. Such text must never
/// reach the terminal as cell content: it would be interpreted as a control
/// sequence instead of being displayed.
pub fn is_control(text : StringView) -> Bool {
  for c in text {
    if is_control_char(c) {
      return true
    }
  }
  false
}

///|
/// Whether this cluster contains a C0 or C1 control character.
pub fn Cluster::is_control(self : Cluster) -> Bool {
  is_control(self.text)
}

///|
fn is_keycap_base(c : Char) -> Bool {
  (c >= '0' && c <= '9') || c == '#' || c == '*'
}

///|
/// Display column width of a single non-ASCII Unicode scalar value.
fn char_width(c : Char, cjk~ : Bool) -> Int32 {
  let code = c.to_int()
  if code < 0x80 {
    return if code >= 0x20 && code < 0x7f { 1 } else { 0 }
  }
  match @ucd.general_category(c) {
    Cc | Zl | Zp | Mn | Me => return 0
    _ => ()
  }
  match @ucd.hangul_syllable_type(c) {
    LeadingJamo => return 2
    VowelJamo | TrailingJamo => return 0
    _ => ()
  }
  if @ucd.is_default_ignorable_code_point(c) {
    return 0
  }
  if @ucd.general_category(c) is Cf {
    return 0
  }
  if @ucd.is_regional_indicator(c) {
    return 1
  }
  if @ucd.is_emoji_presentation(c) {
    return 2
  }
  match @ucd.east_asian_width(c) {
    F | W => 2
    A => if cjk { 2 } else { 1 }
    H | N | Na => 1
  }
}

///|
/// The display width of one extended grapheme cluster in terminal columns.
///
/// Control characters and zero-width clusters have width `0`; narrow characters
/// have width `1`; wide characters (CJK, fullwidth, emoji presentations,
/// variation-16 emoji sequences, emoji modifier / ZWJ / keycap sequences, and
/// regional indicator flag pairs) have width `2`. When `cjk` is `true`,
/// East Asian Ambiguous characters count as `2` columns instead of `1`.
pub fn grapheme_width(grapheme : StringView, cjk~ : Bool = false) -> Int32 {
  let len = grapheme.length()
  if len == 0 {
    return 0
  }
  if len == 1 {
    let unit = grapheme[0].to_int()
    if unit < 0x80 {
      return if unit >= 0x20 && unit < 0x7f { 1 } else { 0 }
    }
  }
  let mut first : Char? = None
  let mut count = 0
  let mut regional_indicators = 0
  let mut has_control = false
  let mut has_vs15 = false
  let mut has_vs16 = false
  let mut has_zwj = false
  let mut has_keycap = false
  let mut has_emoji_modifier = false
  let mut sum = 0
  for c in grapheme {
    if first is None {
      first = Some(c)
    }
    count += 1
    if is_control_char(c) {
      has_control = true
    } else if @ucd.is_regional_indicator(c) {
      regional_indicators += 1
    } else if c == '\u{FE0E}' {
      has_vs15 = true
    } else if c == '\u{FE0F}' {
      has_vs16 = true
    } else if c == '\u{200D}' {
      has_zwj = true
    } else if c == '\u{20E3}' {
      has_keycap = true
    } else if @ucd.is_emoji_modifier(c) {
      has_emoji_modifier = true
    }
    if sum < 2 {
      sum += char_width(c, cjk~)
    }
  }
  guard first is Some(base) else { return 0 }
  if has_control {
    return 0
  }
  if count == 1 {
    return char_width(base, cjk~)
  }
  if regional_indicators >= 2 {
    return 2
  }
  if is_keycap_base(base) && has_vs16 && has_keycap {
    return 2
  }
  if has_zwj && @ucd.is_extended_pictographic(base) {
    return 2
  }
  if @ucd.is_emoji_modifier_base(base) && has_emoji_modifier {
    return 2
  }
  if @ucd.has_emoji_variation_sequence(base) {
    if has_vs16 {
      return 2
    }
    if has_vs15 {
      return 1
    }
  }
  if @ucd.is_emoji_presentation(base) {
    return 2
  }
  sum.min(2)
}

///|
/// The total display width of `text` in terminal columns.
pub fn width(text : StringView, cjk~ : Bool = false) -> Int32 {
  let len = text.length()
  let mut ascii_only = true
  for i in 0..<len {
    let unit = text[i].to_int()
    if unit < 0x20 || unit >= 0x7f {
      ascii_only = false
      break
    }
  }
  if ascii_only {
    return len
  }
  let mut total = 0
  for grapheme in @segmentation.graphemes(text) {
    total += grapheme_width(grapheme, cjk~)
  }
  total
}

///|
/// Cursor over the extended grapheme clusters of a `StringView` and their
/// terminal display widths.
struct Clusters {
  graphemes : @segmentation.Graphemes
  cjk : Bool
}

///|
/// Start iterating the extended grapheme clusters of `text`.
///
/// The cursor is lossless: concatenating every yielded cluster's `text`
/// reproduces `text`. Control characters and zero-width clusters are yielded
/// with `width == 0` so callers can choose whether to keep or drop them.
pub fn clusters(text : StringView, cjk~ : Bool = false) -> Clusters {
  { graphemes: @segmentation.graphemes(text), cjk, }
}

///|
/// Return the next cluster and advance past it, or `None` once exhausted.
pub fn Clusters::next(self : Clusters) -> Cluster? {
  let text = self.graphemes.next()
  if text.is_empty() {
    None
  } else {
    Some({ text, width: grapheme_width(text, cjk=self.cjk), })
  }
}

///|
/// Iterate over the remaining clusters, advancing this cursor.
pub fn Clusters::iter(self : Clusters) -> Iter[Cluster] {
  Iter(() => self.next())
}

///|
/// Return the default UAX #14 line break opportunity after the last cluster
/// yielded by this cursor.
pub fn Clusters::line_break(self : Clusters) -> @segmentation.BreakOpportunity {
  self.graphemes.line_break()
}
