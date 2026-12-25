local SCREEN_WIDTH = 640
local SCREEN_HEIGHT = 360
local LARGEST_ZOOM = 32

if #args < 1 then
  print("usage: view <image>")
  exit(1)
end

local is_ok, image = pcall(loadsprites, args[1])

if not is_ok then
  print(image)
  exit(1)
end

local zoom = 1
local left = (SCREEN_WIDTH - image.width) // 2
local top = (SCREEN_HEIGHT - image.height) // 2
local old_x, old_y = 0, 0
local is_dragging = false

loadpalette(args[1])

function _update()
  if keyp("escape") then exit() end

  local x, y, buttons, wheel = mouse()
  local new_zoom = math.clamp(zoom + wheel, 1, LARGEST_ZOOM)

  -- The place under the mouse stays there.
  left = math.round(x + (left - x) * new_zoom / zoom)
  top = math.round(y + (top - y) * new_zoom / zoom)
  zoom = new_zoom

  if is_dragging then
    left += x - old_x
    top += y - old_y
  end

  is_dragging = buttons > 0
  old_x, old_y = x, y
end

function _draw()
  clear(0)
  sprscale(image, 0, left + image.width * zoom / 2, top + image.height * zoom / 2, zoom)
end
