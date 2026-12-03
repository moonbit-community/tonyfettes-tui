///|
/// How a cell is drawn: its colors and text attributes.
#derive(Eq, Debug)
pub struct Style {
  fg : @color.Color
  bg : @color.Color
  bold : Bool
  italic : Bool
  underline : Bool
  reverse : Bool
}

///|
/// Build a style. Omitted fields keep the terminal default, so `Style()` is
/// unstyled text and `Style(fg=Basic(Red), bold=true)` changes only those two.
pub fn Style::Style(
  fg~ : @color.Color = Default,
  bg~ : @color.Color = Default,
  bold~ : Bool = false,
  italic~ : Bool = false,
  underline~ : Bool = false,
  reverse~ : Bool = false,
) -> Style {
  { fg, bg, bold, italic, underline, reverse, }
}
