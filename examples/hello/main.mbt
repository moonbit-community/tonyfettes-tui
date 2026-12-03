///|
/// Everything the screen shows is derived from this.
struct State {
  input : @textarea.TextArea
  submitted : Array[String]
  // Where the submitted lines are scrolled to. It follows new lines until the
  // user scrolls up.
  scroll : @tui.Scroll
  // The mouse selection over the submitted lines.
  selection : @tui.Selection
  // Shown on the right of the bottom row until the next key press.
  mut notice : String
}

///|
/// The whole screen as a function of the state and the terminal size.
fn view(state : State, size : @tui.Size) -> @tui.Frame {
  let frame = @tui.Frame(width=size.width, height=size.height)
  let dim = @tui.Style(fg=Basic(BrightBlack))
  let title = @tui.Style(fg=Basic(Cyan), bold=true)
  // The input grows with what is typed, up to four rows. Its height has to be
  // known before the screen is split, so measure it at the width it will get.
  let marker = @tui.Paragraph([Span("> ", style=dim)])
  let input_rows = state.input.height(width=size.width - marker.width(), max=4)
  let rows = @tui.Layout::vertical([
    Length(1),
    Length(1),
    Fill(1),
    Length(input_rows),
    Length(1),
  ])
  guard! rows.split(frame.area()) is [header, _, body, prompt, footer]
  // The size label takes the columns it needs; the title gets the rest and is
  // cut off rather than overlapping when the terminal is narrow.
  let size_label = @tui.Paragraph([
    Span(" \{size.width}x\{size.height}", style=dim),
  ])
  let columns = @tui.Layout::horizontal([Fill(1), Length(size_label.width())])
  guard! columns.split(header) is [title_area, size_area]
  frame.paragraph(
    title_area,
    @tui.Paragraph([Span("moonbit-community/tui", style=title)]),
  )
  frame.paragraph(size_area, size_label)
  // Wrap what was submitted to the body's width; the body is a scrolling
  // window onto the result.
  let history : Array[@tui.Paragraph] = []
  for text in state.submitted {
    for line in text.split("\n") {
      history.push(@tui.Paragraph([Span(line)]))
    }
  }
  frame.paragraphs(
    body,
    history,
    wrap=true,
    scroll=state.scroll,
    selection=state.selection,
  )
  let columns = @tui.Layout::horizontal([Length(marker.width()), Fill(1)])
  guard! columns.split(prompt) is [marker_area, input_area]
  frame.paragraph(marker_area, marker)
  state.input.draw(frame, input_area)
  // The hint on the right takes its columns first, so the help text is cut
  // off rather than overlapped on a narrow terminal.
  let more = if state.notice != "" {
    " " + state.notice
  } else if state.scroll.at_bottom() {
    ""
  } else {
    " ↓ 下面还有"
  }
  let more = @tui.Paragraph([Span(more, style=dim)])
  let columns = @tui.Layout::horizontal([Fill(1), Length(more.width())])
  guard! columns.split(footer) is [help, more_area]
  frame.paragraph(
    help,
    @tui.Paragraph([
      Span(
        "Enter 提交 · Shift+Enter 换行 · PgUp/PgDn 滚动 · 拖动复制 · Esc 退出",
        style=dim,
      ),
    ]),
  )
  frame.paragraph(more_area, more)
  frame
}

///|
async fn main {
  @tui.with_screen(mouse=true, screen => {
    let state = State::{
      input: TextArea(),
      submitted: [],
      scroll: Scroll(stick_to_bottom=true),
      selection: Selection(),
      notice: "",
    }
    for ;; {
      screen.draw(view(state, screen.size()))
      match screen.read_event() {
        Input(Key({ code: Escape, .. })) => break
        Input(Key({ code: Char('c'), modifiers, .. })) if modifiers.ctrl() =>
          break
        Input(Key({ code: PageUp, .. })) => {
          state.notice = ""
          state.scroll.page_up()
        }
        Input(Key({ code: PageDown, .. })) => {
          state.notice = ""
          state.scroll.page_down()
        }
        Input(event) => {
          if event is Key(_) {
            state.notice = ""
          }
          // Everything else goes to the text area first. It leaves a plain
          // Enter alone, which is what submits, and ignores mouse events
          // outside its area.
          if state.input.input(event) {
            if event is Mouse({ kind: Press(Left), .. }) {
              state.selection.clear()
            }
          } else {
            match event {
              Key({ code: Enter, .. }) if !state.input.is_empty() => {
                state.submitted.push(state.input.text())
                state.input.clear()
                state.scroll.to_bottom()
              }
              Mouse({ kind: Scroll(Up), .. }) => state.scroll.scroll_by(-3)
              Mouse({ kind: Scroll(Down), .. }) => state.scroll.scroll_by(3)
              Mouse(mouse) => {
                state.selection.mouse(mouse)
                // Copy as soon as the button is released, like a terminal that
                // copies on select.
                if mouse.kind is Release(Left) &&
                  state.selection.text() is Some(text) {
                  screen.set_clipboard(text)
                  state.notice = "已复制 \{text.char_length()} 个字符"
                }
              }
              _ => ()
            }
          }
        }
        _ => ()
      }
    }
  })
}
