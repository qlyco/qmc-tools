-- Selects, moves, pulls and insets.
local building = include("building.lua")
local camera = include("camera.lua")
local constants = include("constants.lua")
local cutting = include("cutting.lua")
local editor = include("editor.lua")
local faces = include("faces.lua")
local objects = include("objects.lua")
local selecting = include("selecting.lua")
local shaping = include("shaping.lua")
local vectors = include("vectors.lua")

local SMALLEST_DRAG = 3
local FLATTEST_VIEW = 0.15

local moving = {}

function moving.start_box()
  if editor.is_editing then editor.select_tool(constants.SELECT) end

  editor.is_boxing = true
end

local function all_corners(list)
  local corners = {}

  for _, face in list do
    corners[face] = {}
    for number in face.points do corners[face][number] = true end
  end

  return corners
end

-- The corners of all tiles that share a point of the handle. For a selected tile, only of the selected ones.
local function corners_at(handle)
  local list = editor.selection[handle.face] and selecting.to_list(editor.all, editor.selection) or editor.all
  local keys, corners = {}, {}

  for _, point in handle.points do keys[faces.to_key(point)] = true end

  for _, face in list do
    for number, point in face.points do
      if keys[faces.to_key(point)] then
        corners[face] = corners[face] or {}
        corners[face][number] = true
      end
    end
  end

  return corners
end

local function range_of_corners(corners)
  local points = {}

  for face, numbers in corners do
    for number in numbers do table.insert(points, face.points[number]) end
  end

  return faces.range({ { points = points } })
end

local function selected_corners()
  if editor.is_editing and editor.has_corners() then return editor.corners end
  if editor.is_editing then return all_corners(selecting.to_list(editor.all, editor.selection)) end

  local corners = {}

  for _, i in editor.chosen_numbers() do
    for face, numbers in all_corners(editor.scene[i].faces) do corners[face] = numbers end
  end

  return corners
end

function moving.selected_middle()
  local low, high = range_of_corners(selected_corners())

  return vectors.between(low, high, 0.5)
end

-- For a drag, start is the point under the mouse. After a shortcut, it's the middle of what moves.
function moving.start_moving(start, old)
  local corners = selected_corners()
  local x, y = mouse()
  local low, high = range_of_corners(corners)

  editor.stroke = editor.snapshot()
  editor.stroke.kind, editor.stroke.x, editor.stroke.y = constants.MOVE, x, y
  editor.stroke.start, editor.stroke.is_free = start or vectors.between(low, high, 0.5), start == nil
  editor.stroke.old, editor.stroke.moved_corners = old or editor.stroke, corners
  editor.stroke.low, editor.stroke.high, editor.stroke.typed = low, high, ""
end

local function select_handle(handle, is_added)
  if handle.is_face and is_added then
    editor.selection, editor.corners = table.clone(editor.selection), {}
    editor.selection[handle.face] = not editor.selection[handle.face] or nil
    return
  elseif handle.is_face then
    if not editor.selection[handle.face] then editor.selection = { [handle.face] = true } end
    editor.corners = {}
    return
  end

  if not is_added and not editor.selection[handle.face] then editor.selection = {} end

  local corners = corners_at(handle)

  for face, numbers in is_added and editor.corners or {} do
    corners[face] = corners[face] or {}
    for number in numbers do corners[face][number] = true end
  end

  editor.corners = corners
end

local function is_handle_selected(handle)
  if handle.is_face then return editor.selection[handle.face] and not editor.has_corners() end

  for face, numbers in corners_at(handle) do
    for number in numbers do
      if editor.corners[face] == nil or not editor.corners[face][number] then return false end
    end
  end

  return true
end

-- Without a selection, a shortcut uses what is under the mouse.
function moving.select_under_mouse(needs_face)
  local x, y = mouse()
  if not editor.is_mouse_in_view() then return end

  if not editor.is_editing then
    local face = camera.find_face(editor.visible, x, y)
    if face == nil then return end

    editor.current = editor.owners[face]
    editor.chosen = { [editor.current] = true }
    return
  end

  local handle = shaping.find_handle(editor.all, editor.selection, x, y)

  if handle and needs_face then
    editor.selection, editor.corners = { [handle.face] = true }, {}
  elseif handle then
    select_handle(handle, false)
  end
end

-- Pull and Inset work with whole tiles.
local function start_on_faces(kind)
  if not editor.is_editing then return end

  editor.select_tool(constants.SELECT)
  editor.corners = {}
  if not editor.has_selection() then moving.select_under_mouse(true) end
  if not editor.has_selection() then return end

  local x, y = mouse()
  local list, normal = selecting.to_list(editor.all, editor.selection), { 0, 0, 0 }
  local low, high = faces.range(list)

  for _, face in list do normal = vectors.add(normal, face.normal, 1) end

  local length = math.sqrt(vectors.dot(normal, normal))

  editor.stroke = editor.snapshot()
  editor.stroke.kind, editor.stroke.x, editor.stroke.y = kind, x, y
  editor.stroke.start, editor.stroke.is_free = vectors.between(low, high, 0.5), true
  editor.stroke.old, editor.stroke.list, editor.stroke.typed = editor.stroke, list, ""
  editor.stroke.normal = length > 0 and vectors.add({ 0, 0, 0 }, normal, 1 / length) or list[1].normal
end

function moving.start_pulling()
  start_on_faces(constants.PULL)
end

function moving.start_insetting()
  start_on_faces(constants.INSET)
end

-- Along the plane that is chosen. When the camera sees it from the side, along the axes that it sees best.
local function free_movement(x, y)
  local stroke = editor.stroke
  local moved_x, moved_y = x - stroke.x, y - stroke.y
  if stroke.axis then return camera.axis_movement(stroke.start, stroke.axis, moved_x, moved_y) end

  local on_plane = { axis = editor.plane.axis, level = stroke.start[editor.plane.axis] }
  local screen_x, screen_y = camera.project(stroke.start)
  if screen_x == nil then return { 0, 0, 0 } end

  if math.abs(camera.ray(screen_x, screen_y)[editor.plane.axis]) < FLATTEST_VIEW then
    return camera.plane_movement(stroke.start, moved_x, moved_y)
  end

  local point = editor.plane_point(screen_x + moved_x, screen_y + moved_y, on_plane)

  return point and vectors.add(point, stroke.start, -1) or stroke.movement or { 0, 0, 0 }
end

-- Always starts from how it was before the stroke.
function moving.change_points(change_point)
  local stroke = editor.stroke

  if not editor.is_editing then
    for _, i in editor.chosen_numbers() do
      editor.scene[i] = objects.with_faces(stroke.scene[i], selecting.changed(stroke.scene[i].faces, change_point))
    end

    return
  end

  editor.all = faces.change_corners(stroke.all, stroke.moved_corners, change_point)
  editor.selection, editor.corners = {}, {}

  for i, face in stroke.all do
    editor.selection[editor.all[i]] = stroke.selection[face]
    editor.corners[editor.all[i]] = stroke.corners[face]
  end
end

-- After a rotation, points can be between two pixels. The lowest corner lands on a whole one.
local function to_pixels(movement)
  local result = vectors.snap(movement, constants.PIXEL)

  for axis, low in editor.stroke.low do
    if result[axis] ~= 0 then
      result[axis] = vectors.round_to(low + movement[axis], constants.PIXEL) - low
    end
  end

  return result
end

function moving.move_selection(x, y)
  local stroke = editor.stroke
  local pixels = tonumber(stroke.typed)

  if stroke.axis and pixels then
    stroke.movement = { 0, 0, 0 }
    stroke.movement[stroke.axis] = pixels * constants.PIXEL
  else
    stroke.movement = to_pixels(free_movement(x, y))
  end

  moving.change_points(function(point) return vectors.add(point, stroke.movement, 1) end)
end

function moving.pull(x, y)
  local stroke = editor.stroke
  local moved_x, moved_y = x - stroke.x, y - stroke.y
  local pixels = tonumber(stroke.typed)

  if pixels then
    local direction = vectors.add({ 0, 0, 0 }, stroke.normal, 1)

    if stroke.axis then
      direction = { 0, 0, 0 }
      direction[stroke.axis] = 1
    end

    stroke.movement = vectors.add({ 0, 0, 0 }, direction, pixels * constants.PIXEL)
  elseif stroke.axis then
    local movement = camera.axis_movement(stroke.start, stroke.axis, moved_x, moved_y)
    stroke.movement = vectors.snap(movement, constants.PIXEL)
  else
    stroke.movement = shaping.pull_movement(stroke.start, stroke.normal, moved_x, moved_y, constants.PIXEL)
  end

  editor.all, editor.selection = stroke.all, stroke.selection

  if vectors.dot(stroke.movement, stroke.movement) > 0 then
    local is_outside = vectors.dot(stroke.movement, stroke.normal) > 0

    editor.all = table.clone(editor.all)
    local pulled = building.pull(editor.all, stroke.list, stroke.movement, is_outside, editor.area, editor.image)
    editor.selection = selecting.from_list(pulled)
  end
end

local function distance_between(x1, y1, x2, y2)
  return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2)
end

-- The distance is how much closer the mouse is to the middle.
function moving.inset(x, y)
  local stroke = editor.stroke
  local center_x, center_y, _, far = camera.project(stroke.start)
  if center_x == nil then return end

  local old_distance = distance_between(stroke.x, stroke.y, center_x, center_y)
  local units = (old_distance - distance_between(x, y, center_x, center_y)) * camera.pixel_size()
  local pixels = tonumber(stroke.typed) or math.round(units * far / camera.distance / constants.PIXEL)

  editor.all, editor.selection, stroke.pixels = stroke.all, stroke.selection, 0

  while pixels > 0 do
    local inner, ring = cutting.inset(stroke.list, pixels * constants.PIXEL)

    if inner then
      editor.all = editor.without(stroke.all, editor.selection)
      table.move(inner, 1, #inner, #editor.all + 1, editor.all)
      table.move(ring, 1, #ring, #editor.all + 1, editor.all)
      editor.selection, stroke.pixels = selecting.from_list(inner), pixels
      return
    end

    pixels -= 1
  end
end

function moving.has_moved(x, y)
  return math.max(math.abs(x - editor.stroke.x), math.abs(y - editor.stroke.y)) >= SMALLEST_DRAG
end

local function start_boxing(x, y)
  editor.stroke = { kind = constants.BOX, x = x, y = y, is_added = key("shift") }
end

-- Something selected can be dragged. It only moves when the mouse goes far enough.
local function wait_for_drag(start, old, handle, is_reselected)
  if not editor.is_anything_selected() then return end

  moving.start_moving(start, old)
  editor.stroke.is_waiting, editor.stroke.handle, editor.stroke.is_reselected = true, handle, is_reselected
end

local function press_tile(x, y)
  local handle = shaping.find_handle(editor.all, editor.selection, x, y)

  if handle == nil then
    start_boxing(x, y)
    return
  end

  local old, was_selected, is_added = editor.snapshot(), is_handle_selected(handle), key("shift")

  if is_added or not was_selected then select_handle(handle, is_added) end

  wait_for_drag(handle.start, old, handle, was_selected and not is_added)
end

local function press_object(x, y)
  local face, point = camera.find_face(editor.visible, x, y)

  if face == nil then
    start_boxing(x, y)
    return
  end

  local old = editor.snapshot()

  editor.current = editor.owners[face]

  local was_selected, is_added = editor.chosen[editor.current], key("shift")

  if is_added then
    editor.chosen = table.clone(editor.chosen)
    editor.chosen[editor.current] = not was_selected or nil
  elseif not was_selected then
    editor.chosen = { [editor.current] = true }
  end

  wait_for_drag(point, old, nil, was_selected and not is_added)
end

function moving.start_selecting(x, y)
  if editor.is_boxing then
    start_boxing(x, y)
  elseif editor.is_editing then
    press_tile(x, y)
  else
    press_object(x, y)
  end
end

function moving.finish_box(x, y)
  local stroke = editor.stroke

  if not stroke.is_added then
    editor.clear_selection()
    editor.chosen = {}
  end

  if moving.has_moved(x, y) then
    local list = editor.is_editing and editor.all or editor.visible

    editor.selection, editor.chosen, editor.corners = table.clone(editor.selection), table.clone(editor.chosen), {}

    for _, face in selecting.in_rectangle(list, stroke.x, stroke.y, x, y) do
      if editor.is_editing then
        editor.selection[face] = true
      else
        editor.current = editor.owners[face]
        editor.chosen[editor.current] = true
      end
    end
  end

  editor.is_boxing = false
end

-- A click on something selected selects only that.
function moving.finish_click()
  local stroke = editor.stroke
  if not stroke.is_reselected then return end

  if editor.is_editing then
    editor.selection = stroke.handle.is_face and {} or editor.selection
    select_handle(stroke.handle, false)
  else
    editor.chosen = { [editor.current] = true }
  end
end

return moving
