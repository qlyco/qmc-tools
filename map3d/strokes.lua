-- What happens from a press of the mouse button until it ends.
local ui = include("libui")
local camera = include("camera.lua")
local constants = include("constants.lua")
local editor = include("editor.lua")
local moving = include("moving.lua")
local rotating = include("rotating.lua")
local shaping = include("shaping.lua")
local tiles = include("tiles.lua")
local vectors = include("vectors.lua")

local RIGHT_BUTTON = 2

local old_buttons = 0

local strokes = {}

local function start_stroke(x, y)
  if not editor.is_editing or editor.tool == constants.SELECT then
    moving.start_selecting(x, y)
  elseif editor.tool == constants.PICKER then
    tiles.pick(x, y)
  elseif editor.tool == constants.CUT then
    tiles.cut(x, y)
  else
    tiles.start_drawing(x, y)
  end
end

local function continue_stroke(x, y)
  local stroke = editor.stroke
  if stroke.kind == constants.BOX or x == stroke.last_x and y == stroke.last_y then return end
  if stroke.is_waiting and not moving.has_moved(x, y) then return end

  stroke.last_x, stroke.last_y, stroke.is_waiting = x, y, false

  if stroke.kind == constants.MOVE then
    moving.move_selection(x, y)
  elseif stroke.kind == constants.ROTATE then
    rotating.rotate(x, y)
  elseif stroke.kind == constants.PULL then
    moving.pull(x, y)
  elseif stroke.kind == constants.INSET then
    moving.inset(x, y)
  elseif editor.tool == constants.PAINT or editor.is_erasing and editor.tool ~= constants.SQUARE then
    tiles.change_face(x, y)
  else
    tiles.draw_cells(x, y)
  end

  editor.update_mesh()
end

local function is_same_list(a, b)
  if #a ~= #b then return false end

  for i, face in a do
    if face.bytes ~= b[i].bytes then return false end
  end

  return true
end

local function cancel_stroke()
  if editor.stroke.old then editor.restore(editor.stroke.old) end

  editor.stroke, editor.is_boxing = nil, false
end

local function finish_stroke(x, y)
  if editor.stroke.kind == constants.BOX then
    moving.finish_box(x, y)
    editor.stroke = nil
    return
  elseif editor.stroke.is_waiting then
    moving.finish_click()
    editor.stroke = nil
    return
  end

  local movement = editor.stroke.movement
  local is_still = editor.stroke.degrees == 0 or movement and vectors.dot(movement, movement) == 0

  if is_still or editor.is_editing and is_same_list(editor.all, editor.stroke.old.all) then
    cancel_stroke()
    return
  end

  editor.stroke = nil
  editor.finish_change()
end

-- On the point, tile or plane under the mouse.
local function place_cursor(x, y)
  local handle = shaping.find_handle(editor.visible, {}, x, y)
  local point = handle and handle.start or editor.plane_point(x, y, editor.plane)
  if point == nil then return end

  editor.cursor = {}

  for axis = 1, 3 do editor.cursor[axis] = vectors.round_to(point[axis], constants.PIXEL) end
end

-- While something moves, G and R switch between moving and rotating it.
local function change_kind()
  local stroke = editor.stroke
  local wants_rotation = stroke.kind == constants.MOVE and keyp("r")

  if wants_rotation or stroke.kind == constants.ROTATE and keyp("g") then
    editor.restore(stroke)
    if wants_rotation then rotating.start(stroke.old) else moving.start_moving(nil, stroke.old) end
  end
end

local function type_number()
  local stroke = editor.stroke
  local old = stroke.typed

  for number = 0, 9 do
    if keyp(tostring(number)) then stroke.typed ..= number end
  end

  if keyp(".") then stroke.typed ..= "." end
  if keyp("-") then stroke.typed = old:sub(1, 1) == "-" and old:sub(2) or "-" .. old end
  if keyp("backspace") then stroke.typed = old:sub(1, -2) end
  if stroke.typed ~= old then stroke.last_x = nil end
end

function strokes.use_view()
  local x, y, buttons = mouse()
  local new_buttons = bit32.band(buttons, bit32.bnot(old_buttons))

  old_buttons = buttons

  if editor.stroke == nil then
    if ui.pressed(0, constants.VIEW_TOP, constants.VIEW_WIDTH, constants.VIEW_HEIGHT) then start_stroke(x, y) end

    if bit32.btest(new_buttons, RIGHT_BUTTON) and key("shift") and editor.is_mouse_in_view() then
      place_cursor(x, y)
    end

    return
  end

  if keyp("escape") or bit32.btest(new_buttons, RIGHT_BUTTON) then
    cancel_stroke()
    return
  end

  local is_finished = not bit32.btest(buttons, camera.LEFT_BUTTON)

  if editor.stroke.is_free then
    is_finished = bit32.btest(new_buttons, camera.LEFT_BUTTON) or keyp("enter")
    change_kind()
    type_number()
  end

  continue_stroke(x, y)

  if is_finished then finish_stroke(x, y) end
end

return strokes
