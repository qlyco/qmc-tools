-- Draws the 3D view.
local building = include("building.lua")
local camera = include("camera.lua")
local constants = include("constants.lua")
local editor = include("editor.lua")
local faces = include("faces.lua")
local shaping = include("shaping.lua")
local tiles = include("tiles.lua")
local vectors = include("vectors.lua")

local GRID_COLOR = 1
local BACKGROUND_COLOR = 24
local MIDDLE_COLOR = 26
local GRID_LINES = 8
local SMALLEST_CELL = 8
local AXIS_LENGTH = 50
local CROSS_SIZE = 0.25

local display = {}

-- Every cell is as big as a new tile.
local function draw_grid()
  local first, second = table.unpack(faces.PLANE_AXES[editor.plane.axis])
  local cell, center = {}, {}

  cell[first], cell[second] = tiles.step_size(editor.plane)
  center[editor.plane.axis] = editor.plane.level

  for _, axis in { first, second } do
    -- Lines that are too close together would fill the whole plane.
    while cell[axis] / camera.pixel_size() < SMALLEST_CELL do cell[axis] *= 2 end

    center[axis] = vectors.round_to(camera.target[axis], cell[axis])
  end

  for _, axes in { { first, second }, { second, first } } do
    local across, along = axes[1], axes[2]
    local pieces = 2 * GRID_LINES * math.ceil(cell[along])

    for i = -GRID_LINES, GRID_LINES do
      local from, to = table.clone(center), table.clone(center)

      from[across] += i * cell[across]
      to[across] += i * cell[across]
      from[along] -= GRID_LINES * cell[along]
      to[along] += GRID_LINES * cell[along]
      camera.draw_line(from, to, from[across] == 0 and MIDDLE_COLOR or GRID_COLOR, pieces, 1.05)
    end
  end
end

local function draw_lines_around(face, color)
  for i, point in face.points do
    camera.draw_line(point, face.points[i % #face.points + 1], color, 1)
  end
end

-- The edges of a box between two corners.
local function draw_range(low, high, color)
  for axis = 1, 3 do
    for number = 0, 3 do
      local from = table.clone(low)
      local second, third = axis % 3 + 1, (axis + 1) % 3 + 1

      if number % 2 == 1 then from[second] = high[second] end
      if number > 1 then from[third] = high[third] end

      local to = table.clone(from)
      to[axis] = high[axis]
      camera.draw_line(from, to, color, 1)
    end
  end
end

local function draw_object(number, color)
  local list = {}

  for _, face in editor.visible do
    if editor.owners[face] == number then table.insert(list, face) end
  end

  if #list == 0 then return end

  local low, high = faces.range(list)
  draw_range(low, high, color)
end

local function draw_new_faces(new_faces)
  drawmesh(faces.to_mesh(new_faces, editor.image.texture), 0, 0, 0)

  for _, face in new_faces do draw_lines_around(face, constants.CURSOR_COLOR) end
end

local function draw_selection()
  if not editor.is_editing then
    for i in editor.chosen do draw_object(i, constants.CURSOR_COLOR) end
    return
  end

  for face in editor.selection do draw_lines_around(face, constants.CURSOR_COLOR) end

  for face, numbers in editor.corners do
    for number in numbers do shaping.draw_point(face.points[number]) end
  end

  if editor.edited == nil or editor.edited.selection ~= editor.selection then return end

  for i in editor.edited.chosen do draw_lines_around(editor.edited.faces[i], constants.CHOSEN_COLOR) end
end

-- A cross with a line for each axis.
local function draw_3d_cursor()
  for axis = 1, 3 do
    local from, to = table.clone(editor.cursor), table.clone(editor.cursor)

    from[axis] -= CROSS_SIZE
    to[axis] += CROSS_SIZE
    camera.draw_line(from, to, constants.CHOSEN_COLOR, 1)
  end

  shaping.draw_point(editor.cursor)
end

local function draw_axis()
  local stroke = editor.stroke
  local axis = stroke.axis or editor.plane.axis
  local from, to = table.clone(stroke.start), table.clone(stroke.start)

  from[axis] -= AXIS_LENGTH
  to[axis] += AXIS_LENGTH
  camera.draw_line(from, to, constants.CURSOR_COLOR, AXIS_LENGTH)
end

local function draw_stroke(x, y)
  local stroke = editor.stroke
  if stroke.axis or stroke.kind == constants.ROTATE then draw_axis() end

  if stroke.kind == constants.BOX then
    local width, height = math.abs(x - stroke.x), math.abs(y - stroke.y)
    rect(math.min(stroke.x, x), math.min(stroke.y, y), width, height, constants.CURSOR_COLOR)
  end
end

local function draw_new_tile(x, y)
  local cell_plane, side = editor.plane, tiles.camera_side(editor.plane)
  if editor.tool == constants.BLOCK then cell_plane, side = tiles.block_plane(x, y) end

  local point = editor.plane_point(x, y, cell_plane)
  if point == nil then return end

  local left, bottom = tiles.find_corner(cell_plane, side, point)

  if editor.tool == constants.BLOCK then
    draw_new_faces(building.block_faces(cell_plane, side, left, bottom, editor.area, editor.image))
  else
    draw_new_faces({ tiles.new_tile(side, left, bottom) })
  end
end

-- What a click would change.
local function draw_cursor(x, y)
  if editor.is_boxing then
    return
  elseif not editor.is_editing then
    local face = camera.find_face(editor.visible, x, y)
    if face and not editor.chosen[editor.owners[face]] then draw_object(editor.owners[face], constants.CHOSEN_COLOR) end
  elseif editor.tool == constants.SELECT then
    local handle = shaping.find_handle(editor.all, editor.selection, x, y)
    if handle then shaping.draw_handle(handle) end
  elseif editor.tool == constants.CUT then
    local _, lines = tiles.find_loop(x, y)

    for _, ends in lines or {} do camera.draw_line(ends[1], ends[2], constants.CURSOR_COLOR, 1) end
  elseif constants.DRAWING_TOOLS[editor.tool] and not editor.is_erasing then
    draw_new_tile(x, y)
  else
    local face = camera.find_face(editor.tool == constants.PICKER and editor.visible or editor.all, x, y)
    if face then draw_lines_around(face, constants.CURSOR_COLOR) end
  end
end

function display.draw_view()
  local x, y, buttons = mouse()

  if editor.visible_angle ~= camera.angle and editor.has_billboard() then editor.update_mesh() end

  clip(0, constants.VIEW_TOP, constants.VIEW_WIDTH, constants.VIEW_HEIGHT)
  fillrect(0, constants.VIEW_TOP, constants.VIEW_WIDTH, constants.VIEW_HEIGHT, BACKGROUND_COLOR)
  scenelight(editor.is_lit, 0.8, 0.8)

  if editor.mesh then drawmesh(editor.mesh, 0, 0, 0) end
  if editor.is_grid_shown then draw_grid() end

  draw_selection()
  if editor.cursor then draw_3d_cursor() end

  if editor.stroke then
    draw_stroke(x, y)
  elseif buttons == 0 and editor.is_mouse_in_view() then
    draw_cursor(x, y)
  end

  clip()
end

return display
