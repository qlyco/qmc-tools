local SCREEN_WIDTH = 320
local SCREEN_HEIGHT = 240
local LARGEST_ZOOM = 32
local BACKGROUND_COLOR = 0
local TEXT_COLOR = 2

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

local is_ok, image = pcall(loadspr, args[1])

if not is_ok then
  print(image)
  exit(1)
end

-- 3 shows every pixel as 3x3, and -3 shows only every third pixel.
local function to_scale(zoom)
  return zoom > 0 and 1 / zoom or -zoom
end

local function next_zoom(zoom, step)
  local new_zoom = zoom + step
  local is_skipped = new_zoom > -2 and new_zoom < 1

  return is_skipped and (step > 0 and 1 or -2) or new_zoom
end

local pixels_per_place = math.ceil(math.max(image.width / SCREEN_WIDTH, image.height / SCREEN_HEIGHT))
local smallest_zoom = pixels_per_place > 1 and -pixels_per_place or 1
local zoom = smallest_zoom
local left = (image.width - SCREEN_WIDTH * to_scale(zoom)) / 2
local top = (image.height - SCREEN_HEIGHT * to_scale(zoom)) / 2
local old_x, old_y = 0, 0
local is_dragging = false

loadpalette(args[1])

function _update()
  if keyp("escape") then exit() end

  local x, y, buttons, wheel = mouse()
  local scale = to_scale(zoom)

  if wheel ~= 0 then
    zoom = math.clamp(next_zoom(zoom, math.sign(wheel)), smallest_zoom, LARGEST_ZOOM)
  end

  -- The pixel under the mouse stays there.
  left += x * (scale - to_scale(zoom))
  top += y * (scale - to_scale(zoom))

  if is_dragging then
    left -= (x - old_x) * scale
    top -= (y - old_y) * scale
  end

  is_dragging = buttons > 0
  old_x, old_y = x, y
end

function _draw()
  clear(BACKGROUND_COLOR)
  camera2d(left, top, 0, to_scale(zoom))
  drawspr(image, 0, 0, 0)
end
