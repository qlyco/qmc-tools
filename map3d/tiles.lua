-- The tools that draw, paint, erase and cut tiles.
local brush = include("brush.lua")
local building = include("building.lua")
local camera = include("camera.lua")
local constants = include("constants.lua")
local cutting = include("cutting.lua")
local editor = include("editor.lua")
local faces = include("faces.lua")
local selecting = include("selecting.lua")

local tiles = {}

function tiles.camera_side(on_plane)
  return camera.position[on_plane.axis] > on_plane.level and 1 or -1
end

-- Where a block goes: on the face under the mouse, or on the plane.
function tiles.block_plane(x, y)
  local face = camera.find_face(editor.visible, x, y)

  if face then
    local face_plane, side = faces.find_plane(face)
    if face_plane then return face_plane, side end
  end

  return editor.plane, tiles.camera_side(editor.plane)
end

-- Tiles line up with others of the same size.
function tiles.step_size(on_plane)
  if editor.tool == constants.BLOCK then return building.block_size(on_plane, editor.area) end

  return brush.size(editor.area)
end

function tiles.find_corner(on_plane, side, point)
  local width, height = tiles.step_size(on_plane)
  local right, up = faces.find_position(on_plane, side, point)

  return right // width * width, up // height * height
end

function tiles.new_tile(side, left, bottom)
  local face_points, uvs = brush.cut_out(editor.area, editor.image)

  return faces.new(faces.on_plane(editor.plane, side, left, bottom, face_points), uvs)
end

-- What draws a face like this one.
local function area_of(face)
  local face_plane, side = faces.find_plane(face)
  if face_plane == nil then return brush.find(editor.image, face.uvs) end

  local positions = {}

  for i, point in face.points do positions[i] = { faces.find_position(face_plane, side, point) } end

  return brush.find(editor.image, face.uvs, positions)
end

function tiles.pick(x, y)
  local face = camera.find_face(editor.visible, x, y)
  if face == nil then return end

  local face_plane = faces.find_plane(face)

  if face_plane then
    editor.levels[face_plane.axis] = face_plane.level
    editor.choose_plane(face_plane.axis)
  end

  editor.area = area_of(face)
  editor.select_tool(editor.tool_before)
end

local function draw_line(column, row, draw_cell)
  local stroke = editor.stroke
  local width, height = column - stroke.last_column, row - stroke.last_row
  local steps = math.max(math.abs(width), math.abs(height), 1)

  for i = 0, steps do
    local part = i / steps
    draw_cell(math.round(stroke.last_column + width * part), math.round(stroke.last_row + height * part))
  end
end

-- Fills an area with tiles, or erases it. It counts in steps from where the stroke started.
local function fill(first_column, first_row, last_column, last_row)
  local stroke = editor.stroke
  local width, height = tiles.step_size(stroke.plane)
  local left, bottom = stroke.left + first_column * width, stroke.bottom + first_row * height
  local columns, rows = last_column - first_column + 1, last_row - first_row + 1

  -- Two triangles can share a cell, so a new tile leaves them.
  faces.remove_inside(
    editor.all, stroke.plane, stroke.side, left, bottom, columns * width, rows * height,
    brush.is_triangle(editor.area) and not editor.is_erasing
  )

  if editor.is_erasing then return end

  for column = 0, columns - 1 do
    for row = 0, rows - 1 do
      faces.put(editor.all, tiles.new_tile(stroke.side, left + column * width, bottom + row * height))
    end
  end
end

local function paint_face(face)
  return faces.new(face.points, brush.uvs(editor.area, editor.image, #face.points))
end

-- It only finds faces from before the stroke, so erasing does not go through to the ones behind.
function tiles.change_face(x, y)
  local face = camera.find_face(editor.stroke.all, x, y)
  if face == nil then return end

  if editor.is_erasing and editor.tool == constants.BLOCK then
    building.dig(editor.all, face)
  elseif editor.is_erasing then
    faces.remove(editor.all, face.key)
  elseif editor.stroke.selection[face] then
    local list, new_list = selecting.to_list(editor.all, editor.selection), {}
    for i, other in list do new_list[i] = paint_face(other) end

    editor.all, editor.selection = selecting.replace(editor.all, list, new_list), selecting.from_list(new_list)
  else
    faces.put(editor.all, paint_face(face))
  end

  editor.corners = {}
end

local function add_block(column, row)
  local stroke = editor.stroke
  if stroke.is_done[column .. " " .. row] then return end

  stroke.is_done[column .. " " .. row] = true

  local width, height = tiles.step_size(stroke.plane)
  local left, bottom = stroke.left + column * width, stroke.bottom + row * height

  local block = building.block_faces(stroke.plane, stroke.side, left, bottom, editor.area, editor.image)

  building.add_block(editor.all, block)
end

function tiles.draw_cells(x, y)
  local stroke = editor.stroke
  local point = editor.plane_point(x, y, stroke.plane)
  if point == nil or stroke.left == nil then return end

  local width, height = tiles.step_size(stroke.plane)
  local right, up = faces.find_position(stroke.plane, stroke.side, point)
  local column, row = (right - stroke.left) // width, (up - stroke.bottom) // height

  -- A straight line from the first tile.
  if stroke.axis then
    if stroke.axis == faces.PLANE_AXES[stroke.plane.axis][1] then row = 0 else column = 0 end

    editor.all, stroke.is_done = table.clone(stroke.all), {}
    stroke.last_column, stroke.last_row = 0, 0
  end

  if editor.tool == constants.SQUARE then
    editor.all = table.clone(stroke.all)
    fill(math.min(column, 0), math.min(row, 0), math.max(column, 0), math.max(row, 0))
  elseif editor.tool == constants.BLOCK then
    draw_line(column, row, add_block)
  else
    draw_line(column, row, function(line_column, line_row) fill(line_column, line_row, line_column, line_row) end)
  end

  stroke.last_column, stroke.last_row = column, row
end

function tiles.find_loop(x, y)
  local face, point = camera.find_face(editor.all, x, y)
  if face == nil then return nil end

  local list = editor.selection[face] and selecting.to_list(editor.all, editor.selection) or editor.all

  return cutting.find_loop(list, face, point, constants.PIXEL)
end

function tiles.cut(x, y)
  local cuts = tiles.find_loop(x, y)
  if cuts == nil then return end

  editor.selection, editor.corners = table.clone(editor.selection), {}
  editor.all = editor.without(editor.all, cuts)

  for face, pieces in cuts do
    table.move(pieces, 1, #pieces, #editor.all + 1, editor.all)

    if editor.selection[face] then
      editor.selection[face], editor.selection[pieces[1]], editor.selection[pieces[2]] = nil, true, true
    end
  end

  editor.finish_change()
end

function tiles.start_drawing(x, y)
  local stroke_plane, side = editor.plane, tiles.camera_side(editor.plane)
  if editor.tool == constants.BLOCK then stroke_plane, side = tiles.block_plane(x, y) end

  local point = editor.plane_point(x, y, stroke_plane)

  editor.stroke = editor.snapshot()
  editor.stroke.kind, editor.stroke.x, editor.stroke.y, editor.stroke.old = constants.DRAW, x, y, editor.stroke
  editor.stroke.plane, editor.stroke.side, editor.stroke.is_done = stroke_plane, side, {}
  editor.all = table.clone(editor.all)

  if point == nil or editor.tool == constants.PAINT then return end

  local width, height = tiles.step_size(stroke_plane)
  local center = { { width / 2, height / 2 } }

  editor.stroke.left, editor.stroke.bottom = tiles.find_corner(stroke_plane, side, point)
  editor.stroke.last_column, editor.stroke.last_row = 0, 0

  if not editor.is_erasing then
    editor.stroke.start = faces.on_plane(stroke_plane, side, editor.stroke.left, editor.stroke.bottom, center)[1]
    editor.stroke.fixed_axis = stroke_plane.axis
  end
end

return tiles
