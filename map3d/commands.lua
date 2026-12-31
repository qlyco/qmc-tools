local actions = include("actions.lua")
local constants = include("constants.lua")
local moving = include("moving.lua")

local commands = {}

-- The name, the shortcut, the icon and what it does. Shortcuts follow Blender where it has the same tool.
commands.TOOLS = {
  { constants.PENCIL, "D", 0 }, { constants.SQUARE, "F", 1 },
  { constants.BLOCK, "C", 6 }, { constants.PAINT, "U", 2 },
  { constants.PICKER, "S", 3 }, { constants.CUT, "Ctrl R", 18 },
  { constants.SELECT, "W", 24 },
}

commands.EDIT_ACTIONS = {
  { "Move", "G", 19, actions.move }, { "Duplicate", "Shift D", 20, actions.duplicate },
  { "Pull", "E", 5, moving.start_pulling }, { "Inset", "I", 17, moving.start_insetting },
  { "Rotate", "R", 13, actions.rotate }, { "Flip", "Ctrl M", 14, actions.flip },
}

commands.OBJECT_ACTIONS = {
  { "New", "Shift A", 21, actions.add_object }, { "Delete", "X", 22, actions.erase },
  { "Move", "G", 19, actions.move }, { "Duplicate", "Shift D", 20, actions.duplicate },
  { "Rotate", "R", 13, actions.rotate }, { "Flip", "Ctrl M", 14, actions.flip },
  { "Join", "Ctrl J", 23, actions.join },
}

-- The last number is the axis that the plane is on.
commands.PLANES = { { "Floor", "7", 10, 2 }, { "Front", "1", 11, 3 }, { "Side", "3", 12, 1 } }

return commands
