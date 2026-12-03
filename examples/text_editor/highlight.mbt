// Syntax highlighting for MoonBit source, emitting UTF-16 offset decorations
// over the whole document.

///|
let keywords : Array[StringView] = [
  "and", "as", "async", "break", "catch", "const", "continue", "defer", "derive",
  "else", "enum", "extend", "extern", "fn", "for", "guard", "if", "impl", "in", "is",
  "let", "letrec", "loop", "match", "mut", "nobreak", "noraise", "priv", "pub", "raise",
  "return", "struct", "suberror", "test", "trait", "try", "type", "using", "while",
  "with",
]

///|
fn is_ident_start(u : Int32) -> Bool {
  u == '_'.to_int() ||
  (u >= 'a'.to_int() && u <= 'z'.to_int()) ||
  (u >= 'A'.to_int() && u <= 'Z'.to_int())
}

///|
fn is_digit(u : Int32) -> Bool {
  u >= '0'.to_int() && u <= '9'.to_int()
}

///|
fn is_ident(u : Int32) -> Bool {
  is_ident_start(u) || is_digit(u)
}

///|
fn is_operator(u : Int32) -> Bool {
  u == '='.to_int() ||
  u == '<'.to_int() ||
  u == '>'.to_int() ||
  u == '!'.to_int() ||
  u == '+'.to_int() ||
  u == '-'.to_int() ||
  u == '*'.to_int() ||
  u == '/'.to_int() ||
  u == '|'.to_int() ||
  u == '&'.to_int() ||
  u == '%'.to_int() ||
  u == ':'.to_int() ||
  u == '~'.to_int() ||
  u == '?'.to_int()
}

///|
fn skip_units(
  text : String,
  from : Int32,
  limit : Int32,
  keep : (Int32) -> Bool,
) -> Int32 {
  let mut index = from
  while index < limit && keep(text[index].to_int()) {
    index += 1
  }
  index
}

///|
/// The index just past the number that starts at `from`. A dot is part of the
/// number only when a digit follows, so `0..<n` is a number and a range, not
/// a number that ends in dots.
fn skip_number(text : String, from : Int32, limit : Int32) -> Int32 {
  let mut index = from
  while index < limit {
    let u = text[index].to_int()
    let fraction = u == '.'.to_int() &&
      index + 1 < limit &&
      is_digit(text[index + 1].to_int())
    if !is_ident(u) && !fraction {
      break
    }
    index += 1
  }
  index
}

///|
/// The index just past the string or character literal that opens at `from`
/// with `quote`, or `limit` if it is never closed on the line.
fn skip_quoted(
  text : String,
  from : Int32,
  limit : Int32,
  quote : Int32,
) -> Int32 {
  let mut index = from + 1
  while index < limit {
    let u = text[index].to_int()
    if u == '\\'.to_int() {
      index = (index + 2).min(limit)
    } else if u == quote {
      return index + 1
    } else {
      index += 1
    }
  }
  limit
}

///|
/// Highlight one line `line_start..<line_end` of `text`, appending styled
/// decorations to `out`.
fn highlight_moonbit_line(
  text : String,
  line_start : Int32,
  line_end : Int32,
  out : Array[@textarea.Decoration],
) -> Unit {
  let mut index = skip_units(text, line_start, line_end, u => u == ' '.to_int())
  // A multi-line string is a run of lines that start with `#|` or `$|`.
  if index + 1 < line_end &&
    (
      text[index].to_int() == '#'.to_int() ||
      text[index].to_int() == '$'.to_int()
    ) &&
    text[index + 1].to_int() == '|'.to_int() {
    out.push(
      @textarea.Decoration(start=index, end=line_end, style=string_style),
    )
    return
  }
  while index < line_end {
    let u = text[index].to_int()
    if u == '/'.to_int() &&
      index + 1 < line_end &&
      text[index + 1].to_int() == '/'.to_int() {
      out.push(
        @textarea.Decoration(start=index, end=line_end, style=comment_style),
      )
      return
    }
    if u == '"'.to_int() {
      let end = skip_quoted(text, index, line_end, '"'.to_int())
      out.push(@textarea.Decoration(start=index, end~, style=string_style))
      index = end
      continue
    }
    if u == '\''.to_int() {
      // A character literal is short; a lone quote is not one.
      let end = skip_quoted(text, index, line_end, '\''.to_int())
      if end - index <= 8 &&
        end - index >= 3 &&
        text[end - 1].to_int() == '\''.to_int() {
        out.push(@textarea.Decoration(start=index, end~, style=string_style))
        index = end
      } else {
        index += 1
      }
      continue
    }
    if is_digit(u) {
      let end = skip_number(text, index, line_end)
      out.push(@textarea.Decoration(start=index, end~, style=number_style))
      index = end
      continue
    }
    if u == '@'.to_int() || u == '#'.to_int() {
      // `@pkg/path` names a package; `#name` is an attribute.
      let end = skip_units(text, index + 1, line_end, u => {
        is_ident(u) || u == '/'.to_int()
      })
      let style = if end > index + 1 { package_style } else { operator_style }
      out.push(@textarea.Decoration(start=index, end~, style~))
      index = end
      continue
    }
    if is_ident_start(u) {
      let end = skip_units(text, index, line_end, is_ident)
      let word = text[index:end]
      let after = skip_units(text, end, line_end, u => u == ' '.to_int())
      let style : @tui.Style? = if keywords.contains(word) {
        Some(keyword_style)
      } else if word is ("true" | "false") {
        Some(number_style)
      } else if u >= 'A'.to_int() && u <= 'Z'.to_int() {
        Some(type_style)
      } else if after < line_end && text[after].to_int() == '('.to_int() {
        Some(function_style)
      } else {
        None
      }
      if style is Some(style) {
        out.push(@textarea.Decoration(start=index, end~, style~))
      }
      index = end
      continue
    }
    if is_operator(u) {
      let end = skip_units(text, index, line_end, is_operator)
      out.push(@textarea.Decoration(start=index, end~, style=operator_style))
      index = end
      continue
    }
    index += 1
  }
}

///|
/// Highlight a full MoonBit document as UTF-16 offset decorations.
fn highlight_moonbit(text : String) -> Array[@textarea.Decoration] {
  let out : Array[@textarea.Decoration] = []
  let len = text.length()
  let mut line_start = 0
  let mut i = 0
  while i < len {
    if text[i].to_int() == '\n'.to_int() {
      highlight_moonbit_line(text, line_start, i, out)
      line_start = i + 1
    }
    i += 1
  }
  highlight_moonbit_line(text, line_start, len, out)
  out
}

///|
/// Whether `path` names a MoonBit source file.
fn is_moonbit(path : String?) -> Bool {
  guard path is Some(path) else { return false }
  path.has_suffix(".mbt") ||
  path.has_suffix(".mbti") ||
  path.has_suffix(".mbtx")
}
