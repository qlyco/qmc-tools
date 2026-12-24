-- The pixels of a picture and the ways to change them.
local TRANSPARENT = 32

local pictures = { TRANSPARENT = TRANSPARENT }

function pictures.new(width, height)
  local pixels = buffer.create(width * height)

  buffer.fill(pixels, 0, TRANSPARENT)

  return { width = width, height = height, pixels = pixels }
end

function pictures.clone(picture)
  return { width = picture.width, height = picture.height, pixels = buffer.fromstring(buffer.tostring(picture.pixels)) }
end

function pictures.is_inside(picture, x, y)
  return x >= 0 and y >= 0 and x < picture.width and y < picture.height
end

local function get_pixel(picture, x, y)
  return buffer.readu8(picture.pixels, y * picture.width + x)
end

local function set_pixel(picture, x, y, color)
  if pictures.is_inside(picture, x, y) then
    buffer.writeu8(picture.pixels, y * picture.width + x, color)
  end
end

local function set_brush(picture, x, y, color, size)
  local offset = (size - 1) // 2

  for brush_y = y - offset, y - offset + size - 1 do
    for brush_x = x - offset, x - offset + size - 1 do
      set_pixel(picture, brush_x, brush_y, color)
    end
  end
end

function pictures.draw_line(picture, x1, y1, x2, y2, color, size)
  local steps = math.max(math.abs(x2 - x1), math.abs(y2 - y1), 1)

  for step = 0, steps do
    local part = step / steps
    set_brush(picture, math.round(x1 + (x2 - x1) * part), math.round(y1 + (y2 - y1) * part), color, size)
  end
end

-- Draws the pixels between two corners that are inside of a shape, or only its edge.
local function draw_shape(picture, x1, y1, x2, y2, color, size, is_filled, is_in_shape)
  for y = math.min(y1, y2), math.max(y1, y2) do
    for x = math.min(x1, x2), math.max(x1, x2) do
      local is_edge = not (is_in_shape(x - 1, y) and is_in_shape(x + 1, y))
        or not (is_in_shape(x, y - 1) and is_in_shape(x, y + 1))

      if is_in_shape(x, y) and (is_filled or is_edge) then
        set_brush(picture, x, y, color, size)
      end
    end
  end
end

function pictures.draw_square(picture, x1, y1, x2, y2, color, size, is_filled)
  local left, right = math.min(x1, x2), math.max(x1, x2)
  local top, bottom = math.min(y1, y2), math.max(y1, y2)

  draw_shape(picture, x1, y1, x2, y2, color, size, is_filled, function(x, y)
    return x >= left and x <= right and y >= top and y <= bottom
  end)
end

function pictures.draw_circle(picture, x1, y1, x2, y2, color, size, is_filled)
  local center_x, center_y = (x1 + x2) / 2, (y1 + y2) / 2
  local radius_x, radius_y = (math.abs(x2 - x1) + 1) / 2, (math.abs(y2 - y1) + 1) / 2

  draw_shape(picture, x1, y1, x2, y2, color, size, is_filled, function(x, y)
    return ((x - center_x) / radius_x) ^ 2 + ((y - center_y) / radius_y) ^ 2 <= 1
  end)
end

-- Flood fill inside of an area.
-- https://en.wikipedia.org/wiki/Flood_fill#Moving_the_recursion_into_a_data_structure
function pictures.fill(picture, start_x, start_y, color, area)
  local old_color = get_pixel(picture, start_x, start_y)
  local waiting = { start_x, start_y }

  if old_color == color then
    return
  end

  while #waiting > 0 do
    local y, x = table.remove(waiting), table.remove(waiting)
    local is_in_area = x >= area.x and y >= area.y and x < area.x + area.width and y < area.y + area.height

    if is_in_area and pictures.is_inside(picture, x, y) and get_pixel(picture, x, y) == old_color then
      set_pixel(picture, x, y, color)

      for _, position in { x + 1, y, x - 1, y, x, y + 1, x, y - 1 } do
        table.insert(waiting, position)
      end
    end
  end
end

function pictures.copy(picture, area)
  local part = pictures.new(area.width, area.height)

  for y = 0, area.height - 1 do
    for x = 0, area.width - 1 do
      if pictures.is_inside(picture, area.x + x, area.y + y) then
        set_pixel(part, x, y, get_pixel(picture, area.x + x, area.y + y))
      end
    end
  end

  return part
end

function pictures.clear(picture, area)
  for y = area.y, area.y + area.height - 1 do
    for x = area.x, area.x + area.width - 1 do
      set_pixel(picture, x, y, TRANSPARENT)
    end
  end
end

-- Draws another picture on top of this one.
function pictures.paste(picture, part, left, top)
  for y = 0, part.height - 1 do
    for x = 0, part.width - 1 do
      local color = get_pixel(part, x, y)

      if color < TRANSPARENT then
        set_pixel(picture, left + x, top + y, color)
      end
    end
  end
end

return pictures
