///|
struct State {
  mut count : Int32
}

///|
fn view(state : State, size : @tui.Size) -> @tui.Frame {
  let frame = @tui.Frame(width=size.width, height=size.height)
  let dim = @tui.Style(fg=Basic(BrightBlack))
  // Two rows at the top; the rest of the screen stays blank.
  let rows = @tui.Layout::vertical([Length(1), Length(1), Fill(1)])
  guard! rows.split(frame.area()) is [count, help, _]
  frame.paragraph(
    count,
    @tui.Paragraph([Span("count: "), Span("\{state.count}")]),
  )
  frame.paragraph(
    help,
    @tui.Paragraph([Span("space: +1 · Esc: quit", style=dim)]),
  )
  frame
}

///|
async fn main {
  @tui.with_screen(screen => {
    let state = State::{ count: 0, }
    for ;; {
      screen.draw(view(state, screen.size()))
      match screen.read_event() {
        Input(Key(key)) =>
          match key.code {
            Escape => break
            Char(' ') => state.count += 1
            _ => ()
          }
        // A resize needs nothing special: the next turn paints a frame of
        // the new size.
        _ => ()
      }
    }
  })
}
