-- Finds the points of the tiles, and draws them.
local camera = include("camera.lua")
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

-- What is under the mouse: a corner, an edge, or a whole face. An edge of the selection is as long as its line.
function shaping.find_handle(all, selection, x, y)
  local face, point = camera.find_face(all, x, y)
  if face == nil then return nil end

  local first, second = find_corners(face, x, y)
  if first == nil then return { face = face, points = face.points, is_face = true, start = point } end

  local a, b = face.points[first], second and face.points[second]
  local handle = { face = face, points = { a, b }, start = a }

  for other in b and selection[face] and selection or {} do
    for _, other_point in other.points do
      if is_on_line(other_point, a, b) then table.insert(handle.points, other_point) end
    end
  end

  return handle
end

-- How far the mouse pulls along a normal.
local function pull_distance(start, normal, moved_x, moved_y)
  local distance = camera.distance_along(start, normal, moved_x, moved_y)

  -- It points at the camera.
  if distance == 0 then distance = -moved_y * camera.pixel_size() end

  return distance
end

function shaping.pull_movement(start, normal, moved_x, moved_y, step)
  local distance = vectors.round_to(pull_distance(start, normal, moved_x, moved_y), step)
  local movement = vectors.add({ 0, 0, 0 }, normal, distance)

  for axis = 1, 3 do movement[axis] = vectors.round_to(movement[axis], step) end

  return movement
end

local function draw_square(point, size, color)
  local x, y = camera.project(point)

  if x then
    fillrect(x - size // 2 - 1, y - size // 2 - 1, size + 2, size + 2, 0)
    fillrect(x - size // 2, y - size // 2, size, size, color)
  end
end

function shaping.draw_point(point)
  draw_square(point, 3, HOVER_COLOR)
end

function shaping.draw_handle(handle)
  for i, point in handle.face.points do
    camera.draw_line(point, handle.face.points[i % #handle.face.points + 1], POINT_COLOR, 1)
  end

  for _, point in handle.face.points do draw_square(point, 3, POINT_COLOR) end

  for _, point in handle.points do shaping.draw_point(point) end
end

return shaping
