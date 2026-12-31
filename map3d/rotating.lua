-- Rotates the selection around the cursor, or around its middle.
local camera = include("camera.lua")
local constants = include("constants.lua")
local editor = include("editor.lua")
local moving = include("moving.lua")
local vectors = include("vectors.lua")

-- Rounding this fine removes the error of sin and cos, and keeps whole pixels.
local SMALLEST_STEP = 1 / 4096

local rotating = {}

-- Clockwise on the screen, in degrees.
local function mouse_angle(x, y)
  local center_x, center_y = camera.project(editor.stroke.start)

  return center_x and math.deg(math.atan2(y - center_y, x - center_x)) or 0
end

function rotating.start(old)
  local x, y = mouse()

  moving.start_moving(nil, old)
  editor.stroke.kind = constants.ROTATE
  editor.stroke.start = editor.cursor or editor.stroke.start
  editor.stroke.degrees, editor.stroke.mouse_degrees = 0, 0
  editor.stroke.last_angle = mouse_angle(x, y)
end

-- 1 when a rotation from the second to the third axis is clockwise on the screen, or -1.
local function find_direction(second, third)
  local start = editor.stroke.start
  local to_second, to_third = table.clone(start), table.clone(start)

  to_second[second] += 0.1
  to_third[third] += 0.1

  local x, y = camera.project(start)
  local x2, y2 = camera.project(to_second)
  local x3, y3 = camera.project(to_third)
  if x == nil or x2 == nil or x3 == nil then return 1 end

  return (x2 - x) * (y3 - y) - (y2 - y) * (x3 - x) < 0 and -1 or 1
end

-- After a quarter turn, whole pixels stay whole pixels. For that, the middle has to move half a pixel sometimes.
-- The other way when it's higher than wide, so two turns bring it back to the same place.
local function find_center(second, third)
  local stroke = editor.stroke
  local center = table.clone(stroke.start)
  local half_pixels = (center[second] + center[third]) * 2 / constants.PIXEL

  if editor.cursor == nil and half_pixels % 2 == 1 then
    local is_wide = stroke.high[second] - stroke.low[second] > stroke.high[third] - stroke.low[third]
    center[second] += (is_wide and 0.5 or -0.5) * constants.PIXEL
  end

  return center
end

function rotating.rotate(x, y)
  local stroke = editor.stroke
  local axis = stroke.axis or editor.plane.axis
  local second, third = axis % 3 + 1, (axis + 1) % 3 + 1
  local new_angle = mouse_angle(x, y)

  -- The short way around from the last angle, so it can go around more than once.
  stroke.mouse_degrees -= (new_angle - stroke.last_angle + 180) % 360 - 180
  stroke.last_angle = new_angle
  stroke.degrees = tonumber(stroke.typed) or math.round(stroke.mouse_degrees)

  local center, angle = find_center(second, third), math.rad(-stroke.degrees * find_direction(second, third))
  local sine, cosine = math.sin(angle), math.cos(angle)

  moving.change_points(function(point)
    local a, b = point[second] - center[second], point[third] - center[third]
    local result = table.clone(point)

    result[second] = vectors.round_to(center[second] + a * cosine - b * sine, SMALLEST_STEP)
    result[third] = vectors.round_to(center[third] + a * sine + b * cosine, SMALLEST_STEP)

    return result
  end)
end

return rotating
