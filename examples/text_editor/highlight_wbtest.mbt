///|
/// The decorations of `text` as `slice:style` pairs, naming each style by what
/// it is used for.
fn tokens(text : String) -> String {
  let names = [
    (comment_style, "comment"),
    (keyword_style, "keyword"),
    (string_style, "string"),
    (number_style, "number"),
    (type_style, "type"),
    (function_style, "function"),
    (package_style, "package"),
    (operator_style, "operator"),
  ]
  let parts = []
  for decoration in highlight_moonbit(text) {
    let mut name = "plain"
    for pair in names {
      if pair.0 == decoration.style {
        name = pair.1
      }
    }
    if name != "plain" {
      parts.push("\{text[decoration.start:decoration.end]}:\{name}")
    }
  }
  parts.join(" ")
}

///|
test "moonbit tokens" {
  inspect(
    tokens("pub fn Frame::text(self : Frame, row~ : Int) -> Unit {"),
    content=(
      #|pub:keyword fn:keyword Frame:type :::operator text:function ::operator Frame:type ~:operator ::operator Int:type ->:operator Unit:type
    ),
  )
  inspect(
    tokens("  let dim = @tui.Style(fg=Basic(BrightBlack))"),
    content=(
      #|let:keyword =:operator @tui:package Style:type =:operator Basic:type BrightBlack:type
    ),
  )
  inspect(
    tokens("  if count >= 10 && name != \"a // b\" { // trailing"),
    content=(
      #|if:keyword >=:operator 10:number &&:operator !=:operator "a // b":string // trailing:comment
    ),
  )
  inspect(
    tokens("    #|a string line, not a // comment"),
    content=(
      #|#|a string line, not a // comment:string
    ),
  )
  inspect(
    tokens("///| top-level marker"),
    content=(
      #|///| top-level marker:comment
    ),
  )
  inspect(
    tokens("  Char('x') | '\\n' => it's fine"),
    content=(
      #|Char:type 'x':string |:operator '\n':string =>:operator
    ),
  )
  inspect(
    tokens("#deprecated(\"use x\")"),
    content=(
      #|#deprecated:package "use x":string
    ),
  )
  inspect(
    tokens("  for i in 0..<0x1f { total += 1.5 }"),
    content=(
      #|for:keyword in:keyword 0:number <:operator 0x1f:number +=:operator 1.5:number
    ),
  )
  // Multi-line document highlighting preserves offsets across newlines.
  inspect(
    tokens("let x = 1\n// hi\nfn f() {}"),
    content=(
      #|let:keyword =:operator 1:number // hi:comment fn:keyword f:function
    ),
  )
}

///|
test "decorations are in-bounds and non-overlapping" {
  let samples = [
    "", "   ", "fn main {", "  \"unterminated", "  'x", "let s = \"a\\\"b\" + 'c'",
    "你好 // 中文注释", "@pkg/path.f(x~, y?=1)", "a=>b->c::d", "#|", "$|x",
    "@ # '", "let a = 1\nlet b = \"你好\"\n// end",
  ]
  for text in samples {
    let mut prev_end = 0
    for decoration in highlight_moonbit(text) {
      assert_true(decoration.start >= prev_end)
      assert_true(decoration.start < decoration.end)
      assert_true(decoration.end <= text.length())
      prev_end = decoration.end
    }
  }
}

///|
test "moonbit file detection" {
  assert_true(is_moonbit(Some("a/b.mbt")))
  assert_true(is_moonbit(Some("pkg.generated.mbti")))
  assert_true(is_moonbit(Some("script.mbtx")))
  assert_true(!is_moonbit(Some("notes.txt")))
  assert_true(!is_moonbit(None))
}
