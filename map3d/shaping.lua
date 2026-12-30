-- Finds and moves the points of the tiles.
local camera = include("camera.lua")
local faces = include("faces.lua")
local vectors = include("vectors.lua")

local shaping = {}

local SMALLEST_REACH = 1.5
local LARGEST_REACH = 5
local POINT_COLOR = 3
local HOVER_COLOR = 14
local SAME_LINE = 0.0001

local function distance_to_line(a, b, x, y)
  local width, height = b.x - a.x, b.y - a.y
  local part = ((x - a.x) * width + (y - a.y) * height) / math.max(width * width + height * height, 1)

  part = math.clamp(part, 0, 1)

  return math.sqrt((a.x + part * width - x) ^ 2 + (a.y + part * height - y) ^ 2)
end

-- Small faces have a smaller reach, so there is space for the edges and the middle.
local function find_reach(corners)
  local shortest = math.huge

  for i, corner in corners do
    local next_corner = corners[i % #corners + 1]
    shortest = math.min(shortest, math.sqrt((next_corner.x - corner.x) ^ 2 + (next_corner.y - corner.y) ^ 2))
  end

  return math.clamp(shortest / 4, SMALLEST_REACH, LARGEST_REACH)
end

local function is_on_line(point, a, b)
  local cross = vectors.cross(vectors.add(b, a, -1), vectors.add(point, a, -1))

  return vectors.dot(cross, cross) < SAME_LINE
end

-- Returns the numbers of the points of a corner or an edge under the mouse. Nothing for the middle.
local function find_corners(face, x, y)
  local corners = camera.project_face(face)
  local reach = find_reach(corners)
  local best, best_distance = nil, reach

  for i, corner in corners do
    if distance_to_line(corner, corner, x, y) < reach then return i end
  end

  for i, corner in corners do
    local distance = distance_to_line(corner, corners[i % #corners + 1], x, y)

    if distance < best_distance then
      best, best_distance = i, distance
    end
  end

  if best then return best, best % #corners + 1 end

  return nil
end

-- What the mouse would move: a corner, an edge, or a whole face.
-- An edge of the selection takes the rest of its line with it, and the middle takes the whole selection.
-- When nothing is selected there, the faces that share the points follow.
function shaping.find_handle(shown, selection, x, y)
  local face = camera.find_face(shown, x, y)
  if face == nil then return nil end

  local handle = { face = face, points = {}, pivots = {} }

  if selection[face] then handle.only = selection end

  local first, second

  if face.pivot == nil then first, second = find_corners(face, x, y) end

  if first then
    handle.points = { face.points[first], second and face.points[second] }
  elseif face.pivot then
    handle.pivots = { face.pivot }
  else
    handle.points = face.points
    handle.is_face = true
  end

  if not selection[face] or first and not second then return handle end

  local a, b = handle.points[1], handle.points[2]

  handle.points = table.clone(handle.points)

  for other in selection do
    if other.pivot and not first then table.insert(handle.pivots, other.pivot) end

    for _, point in other.pivot and {} or other.points do
      if not first or is_on_line(point, a, b) then table.insert(handle.points, point) end
    end
  end

  return handle
end

-- How far the mouse pulls a face along its normal.
local function pull_distance(face, moved_x, moved_y)
  local distance = camera.distance_along(face.points[1], face.normal, moved_x, moved_y)

  -- The face looks at the camera.
  if distance == 0 then distance = -moved_y * camera.pixel_size() end

  return distance
end

-- Returns the movement, and if it goes out of the front of the face.
function shaping.pull_movement(face, moved_x, moved_y, step)
  local distance = vectors.round_to(pull_distance(face, moved_x, moved_y), step)
  local movement = vectors.add({ 0, 0, 0 }, face.normal, distance)

  for axis = 1, 3 do movement[axis] = vectors.round_to(movement[axis], step) end

  return movement, distance > 0
end

local function to_keys(points)
  local keys = {}

  for _, point in points do keys[faces.to_key(point)] = true end

  return keys
end

-- locked_axis is nil when the movement is free.
function shaping.move(all, handle, moved_x, moved_y, step, locked_axis)
  local start = handle.face.pivot or handle.points[1]
  local movement

  if locked_axis then
    movement = vectors.snap(camera.axis_movement(start, locked_axis, moved_x, moved_y), step)
  elseif handle.is_face then
    movement = shaping.pull_movement(handle.face, moved_x, moved_y, step)
  else
    movement = vectors.snap(camera.plane_movement(start, moved_x, moved_y), step)
  end

  handle.movement = movement

  return faces.move_points(all, to_keys(handle.points), to_keys(handle.pivots), movement, handle.only)
end

local function draw_square(point, size, color)
  local x, y = camera.project(point)

  if x then
    fillrect(x - size // 2 - 1, y - size // 2 - 1, size + 2, size + 2, 0)
    fillrect(x - size // 2, y - size // 2, size, size, color)
  end
end

function shaping.draw(handle)
  local movement = handle.movement or { 0, 0, 0 }

  if handle.movement == nil and handle.face.pivot == nil then
    for i, point in handle.face.points do
      camera.draw_line(point, handle.face.points[i % #handle.face.points + 1], POINT_COLOR, 1)
    end

    for _, point in handle.face.points do draw_square(point, 3, POINT_COLOR) end
  end

  for _, point in handle.points do draw_square(vectors.add(point, movement, 1), 3, HOVER_COLOR) end
  for _, pivot in handle.pivots do draw_square(vectors.add(pivot, movement, 1), 3, HOVER_COLOR) end
end

return shaping
