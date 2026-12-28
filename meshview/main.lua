local TURN_SPEED = 0.01
local SLOW_TURN_SPEED = 0.006
local ZOOM_SPEED = 0.15
local CLOSEST = 1.2
local FARTHEST = 8
local BACKGROUND_COLOR = 24
local TEXT_COLOR = 3
local QUIET_COLOR = 2
local SCREEN_WIDTH = 320
local MARGIN = 4

if #args < 1 then
  function _update()
    if keyp("escape") then exit() end
  end

  function _draw()
    clear(BACKGROUND_COLOR)
    text("No file", 132, 114, TEXT_COLOR)
  end

  return
end

local path = args[1]
local is_ok, mesh = pcall(loadmesh, path)

if not is_ok then
  print(mesh)
  exit(1)
end

local angle, tilt = -0.8, 0.4
local distance = 2
local old_x, old_y = 0, 0
local is_dragging = false
local is_turning_itself = true

-- The center of the bounding box. In OBJ files, z goes the other way.
local function find_center(content)
  local low = { math.huge, math.huge, math.huge }
  local high = { -math.huge, -math.huge, -math.huge }

  for line in content:gmatch("[^\r\n]+") do
    local x, y, z = line:match("^%s*v%s+(%S+)%s+(%S+)%s+(%S+)")

    for axis, number in x and { tonumber(x), tonumber(y), tonumber(z) } or {} do
      low[axis] = math.min(low[axis], number)
      high[axis] = math.max(high[axis], number)
    end
  end

  return (low[1] + high[1]) / 2, (low[2] + high[2]) / 2, -(low[3] + high[3]) / 2
end

mesh = loadmesh(path, find_center(fetch(path)))

function _update()
  if keyp("escape") then exit() end

  local x, y, buttons, wheel = mouse()

  if is_dragging then
    angle += (x - old_x) * TURN_SPEED
    tilt = math.clamp(tilt + (y - old_y) * TURN_SPEED, -math.pi / 2, math.pi / 2)
    is_turning_itself = false
  elseif is_turning_itself then
    angle += SLOW_TURN_SPEED
  end

  distance = math.clamp(distance - wheel * ZOOM_SPEED, CLOSEST, FARTHEST)
  is_dragging = buttons > 0
  old_x, old_y = x, y
end

function _draw()
  local away = distance * mesh.radius
  local x = -math.sin(angle) * math.cos(tilt) * away
  local z = -math.cos(angle) * math.cos(tilt) * away

  clear(BACKGROUND_COLOR)
  camera3d(x, math.sin(tilt) * away, z, tilt, angle)
  drawmesh(mesh, 0, 0, 0)

  local count = mesh.count .. " triangles"

  text(path:match("[^/]*$"), MARGIN, 3, TEXT_COLOR)
  text(count, SCREEN_WIDTH - MARGIN - #count * 8, 3, QUIET_COLOR)
end
