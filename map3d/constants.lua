local brush = include("brush.lua")

return {
  -- The size of a pixel of the image in the model. Everything moves in this step.
  PIXEL = 1 / brush.PIXELS_PER_UNIT,

  VIEW_TOP = 18,
  VIEW_WIDTH = 280,
  VIEW_HEIGHT = 160,

  PANEL_COLOR = 0,
  CURSOR_COLOR = 14,
  CHOSEN_COLOR = 3,

  PENCIL = "Pencil",
  SQUARE = "Square",
  BLOCK = "Block",
  PAINT = "Paint",
  PICKER = "Picker",
  CUT = "Cut",
  SELECT = "Select",
  DRAWING_TOOLS = { Pencil = true, Square = true, Block = true },

  DRAW = "Draw",
  MOVE = "Move",
  PULL = "Pull",
  INSET = "Inset",
  ROTATE = "Rotate",
  BOX = "Box",

  AXIS_NAMES = { "X", "Y", "Z" },
}
