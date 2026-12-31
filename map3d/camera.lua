-- The camera turns around a target, which is in the middle of the view.
local vectors = include("vectors.lua")

local FOCAL_LENGTH = 200
local SCREEN_CENTER_X = 160
local SCREEN_CENTER_Y = 120
local TURN_SPEED = 0.01
local ZOOM_SPEED = 1.15
local CLOSEST = 2
local FARTHEST = 100
local SAME_DEPTH = 0.00001
local LEFT_BUTTON, MIDDLE_BUTTON = 1, 4

local VIEW_CENTER_X = 140
local VIEW_CENTER_Y = 98

local camera = {
  tilt = 0.5, angle = -0.6, distance = 14, target = { 0, 0, 0 }, position = { 0, 0, 0 },
  LEFT_BUTTON = LEFT_BUTTON,
}
local old_x, old_y = 0, 0
local old_buttons = 0
-- Only when the button was pressed in the view.
local is_moving = false

local function directions()
  local right = { math.cos(camera.angle), 0, -math.sin(camera.angle) }
  local forward = {
    math.sin(camera.angle) * math.cos(camera.tilt),
    -math.sin(camera.tilt),
    math.cos(camera.angle) * math.cos(camera.tilt),
  }

  return right, vectors.cross(forward, right), forward
end

function camera.pixel_size()
  return camera.distance / FOCAL_LENGTH
end

-- The middle button turns, and moves with Shift.
function camera.use_mouse(is_in_view, is_locked)
  local x, y, buttons, wheel = mouse()
  local moved_x, moved_y = x - old_x, y - old_y

  if old_buttons == 0 or is_locked then is_moving = is_in_view and not is_locked end

  old_x, old_y, old_buttons = x, y, buttons

  if is_moving and buttons == MIDDLE_BUTTON and not key("shift") then
    camera.angle += moved_x * TURN_SPEED
    camera.tilt = math.clamp(camera.tilt + moved_y * TURN_SPEED, -math.pi / 2, math.pi / 2)
  elseif is_moving and buttons == MIDDLE_BUTTON then
    local right, up = directions()
    camera.target = vectors.add(camera.target, right, -moved_x * camera.pixel_size())
    camera.target = vectors.add(camera.target, up, moved_y * camera.pixel_size())
  end

  if is_in_view and not is_locked then
    camera.distance = math.clamp(camera.distance * ZOOM_SPEED ^ -wheel, CLOSEST, FARTHEST)
  end
end

function camera.use()
  local right, up, forward = directions()
  local position = vectors.add(camera.target, forward, -camera.distance)

  position = vectors.add(position, right, (SCREEN_CENTER_X - VIEW_CENTER_X) * camera.pixel_size())
  position = vectors.add(position, up, (VIEW_CENTER_Y - SCREEN_CENTER_Y) * camera.pixel_size())
  camera.position = position
  camera3d(position[1], position[2], position[3], camera.tilt, camera.angle)
end

-- From the camera through a position on the screen. At a length of 1, the depth is 1.
function camera.ray(x, y)
  local right, up, forward = directions()
  local ray = vectors.add(forward, right, (x - SCREEN_CENTER_X) / FOCAL_LENGTH)

  return vectors.add(ray, up, (SCREEN_CENTER_Y - y) / FOCAL_LENGTH)
end

function camera.project(point)
  return project3d(point[1], point[2], point[3])
end

-- How far the mouse moved in a direction, in units. The direction starts at the point.
function camera.distance_along(point, direction, moved_x, moved_y)
  local x1, y1 = camera.project(point)
  local x2, y2 = camera.project(vectors.add(point, direction, 0.1))
  if x1 == nil or x2 == nil then return 0 end

  local width, height = (x2 - x1) * 10, (y2 - y1) * 10
  local length = width * width + height * height

  -- A direction that points at the camera has no length on the screen.
  if length < 1 then return 0 end

  return (moved_x * width + moved_y * height) / length
end

-- A movement of the mouse along only one axis.
function camera.axis_movement(point, axis, moved_x, moved_y)
  local direction = { 0, 0, 0 }
  direction[axis] = 1

  return vectors.add({ 0, 0, 0 }, direction, camera.distance_along(point, direction, moved_x, moved_y))
end

-- Splits a movement of the mouse into the two axes that the camera sees best.
function camera.plane_movement(point, moved_x, moved_y)
  local _, _, forward = directions()
  local flat = 1

  for i = 2, 3 do
    if math.abs(forward[i]) > math.abs(forward[flat]) then flat = i end
  end

  local first, second = flat == 1 and 3 or 1, flat == 2 and 3 or 2
  local a, b = { 0, 0, 0 }, { 0, 0, 0 }
  a[first], b[second] = 0.1, 0.1

  local x, y = camera.project(point)
  local a_x, a_y = camera.project(vectors.add(point, a, 1))
  local b_x, b_y = camera.project(vectors.add(point, b, 1))
  local movement = { 0, 0, 0 }
  if x == nil or a_x == nil or b_x == nil then return movement end

  a_x, a_y, b_x, b_y = (a_x - x) * 10, (a_y - y) * 10, (b_x - x) * 10, (b_y - y) * 10

  local determinant = a_x * b_y - a_y * b_x
  movement[first] = (moved_x * b_y - moved_y * b_x) / determinant
  movement[second] = (a_x * moved_y - a_y * moved_x) / determinant

  return movement
end

-- Returns the points on the screen, or nil when the face is behind the camera or shows its back.
function camera.project_face(face)
  local corners, area = {}, 0

  for i, point in face.points do
    local x, y, _, far = camera.project(point)
    if x == nil then return nil end
    corners[i] = { x = x, y = y, far = far }
  end

  for i, corner in corners do
    local next_corner = corners[i % #corners + 1]
    area += corner.x * next_corner.y - next_corner.x * corner.y
  end

  return area < 0 and corners or nil
end

-- 1 / depth is linear on the screen, so barycentric coordinates give the depth at a position.
-- https://en.wikipedia.org/wiki/Barycentric_coordinate_system
local function depth_at(a, b, c, x, y)
  local whole = (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
  if whole == 0 then return nil end

  local v = ((x - a.x) * (c.y - a.y) - (c.x - a.x) * (y - a.y)) / whole
  local w = ((b.x - a.x) * (y - a.y) - (x - a.x) * (b.y - a.y)) / whole
  if v < 0 or w < 0 or v + w > 1 then return nil end

  return 1 / ((1 - v - w) / a.far + v / b.far + w / c.far)
end

-- Returns the closest face at a position on the screen, and the point there.
-- When a tile is on top of another one, that's the newer one.
function camera.find_face(faces, x, y)
  local best, best_depth = nil, math.huge

  for _, face in faces do
    local corners = camera.project_face(face) or {}

    for i = 2, #corners - 1 do
      local far = depth_at(corners[1], corners[i], corners[i + 1], x, y)

      if far and far < best_depth * (1 + SAME_DEPTH) then
        best, best_depth = face, far
      end
    end
  end

  if best == nil then return nil end

  return best, vectors.add(camera.position, camera.ray(x, y), best_depth)
end

-- Draws in pieces, so that other parts can cover some of them.
function camera.draw_line(a, b, color, pieces, depth_factor)
  local side = vectors.add(b, a, -1)

  for i = 0, pieces - 1 do
    local from, to = vectors.add(a, side, i / pieces), vectors.add(a, side, (i + 1) / pieces)
    local x1, y1, _, far1 = camera.project(from)
    local x2, y2, _, far2 = camera.project(to)

    if x1 and x2 then
      if depth_factor then depth((far1 + far2) / 2 * depth_factor) end
      line(x1, y1, x2, y2, color)
    end
  end

  depth()
end

return camera
