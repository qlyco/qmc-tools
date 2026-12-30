-- What gets drawn: { points, turns, is_flipped }. The points are 3 or 4 corners of an area of the image,
-- in pixels, counterclockwise from the top left.
local brush = {}

-- A little inside of the area, so the pixels next to it are never visible.
local BORDER = 0.02
local SAME_PLACE = 0.001

brush.PIXELS_PER_UNIT = 16

function brush.new(left, top, width, height, is_triangle)
  local right, bottom = left + width, top + height

  return {
    points = { { left, top }, { left, bottom }, { right, bottom }, not is_triangle and { right, top } or nil },
    turns = 0, is_flipped = false,
  }
end

function brush.is_triangle(area)
  return #area.points == 3
end

function brush.range(area)
  local left, right, top, bottom = math.huge, -math.huge, math.huge, -math.huge

  for _, point in area.points do
    left, right = math.min(left, point[1]), math.max(right, point[1])
    top, bottom = math.min(top, point[2]), math.max(bottom, point[2])
  end

  return left, top, right, bottom
end

-- The rectangle around an area, for faces that can't have another shape.
function brush.around(area)
  local left, top, right, bottom = brush.range(area)
  local result = brush.new(left, top, right - left, bottom - top)

  result.turns, result.is_flipped = area.turns, area.is_flipped

  return result
end

-- The size in the model.
function brush.size(area)
  local left, top, right, bottom = brush.range(area)
  local width = math.max(right - left, 1) / brush.PIXELS_PER_UNIT
  local height = math.max(bottom - top, 1) / brush.PIXELS_PER_UNIT
  if area.turns % 2 == 1 then return height, width end

  return width, height
end

local function to_uv(area, image, point)
  local left, top, right, bottom = brush.range(area)
  local x = point[1] + math.sign(left + right - 2 * point[1]) * BORDER
  local y = point[2] + math.sign(top + bottom - 2 * point[2]) * BORDER

  return { x / image.width, y / image.height }
end

-- The points in the order that they are used in, after flipping and turning.
local function turned_points(area)
  local count, result = #area.points, {}

  for i = 1, count do
    local number = (i - 1 + area.turns) % count + 1
    result[i] = area.points[area.is_flipped and count + 1 - number or number]
  end

  return result
end

-- For a face that already has a shape.
function brush.uvs(area, image, count)
  local points, uvs = turned_points(area), {}

  for i = 1, count do uvs[i] = to_uv(area, image, points[math.min(i, #points)]) end

  return uvs
end

local function signed_area(points)
  local result = 0

  for i, point in points do
    local next_point = points[i % #points + 1]
    result += point[1] * next_point[2] - next_point[1] * point[2]
  end

  return result
end

-- A face with the shape of the area. Returns how far its points are to the right and up, and the uvs.
function brush.cut_out(area, image)
  local left, top, right, bottom = brush.range(area)
  local points, uvs = {}, {}

  for i, point in turned_points(area) do
    local width, height = right - left, bottom - top
    local x, y = point[1] - left, bottom - point[2]

    if area.is_flipped then x = width - x end

    for _ = 1, area.turns do
      x, y = y, width - x
      width, height = height, width
    end

    points[i], uvs[i] = { x / brush.PIXELS_PER_UNIT, y / brush.PIXELS_PER_UNIT }, to_uv(area, image, point)
  end

  -- The front has to be counterclockwise.
  if signed_area(points) < 0 then
    for i = 1, #points // 2 do
      local other = #points + 1 - i
      points[i], points[other] = points[other], points[i]
      uvs[i], uvs[other] = uvs[other], uvs[i]
    end
  end

  return points, uvs
end

local function to_pixels(image, uvs)
  local pixels = {}

  for i, uv in uvs do pixels[i] = { math.round(uv[1] * image.width), math.round(uv[2] * image.height) } end

  return pixels
end

-- The area that a face uses, with the points in the same order.
function brush.from_uvs(image, uvs)
  return { points = to_pixels(image, uvs), turns = 0, is_flipped = false }
end

local function is_same_shape(a, b)
  for i, point in a do
    for axis = 1, 2 do
      if math.abs(point[axis] - a[1][axis] - b[i][axis] + b[1][axis]) > SAME_PLACE then return false end
    end
  end

  return true
end

local function is_upright(points)
  local a, b, c, d = table.unpack(points)

  return d and a[1] <= d[1] and b[1] <= c[1] and a[2] <= b[2] and d[2] <= c[2]
end

-- The brush that draws a face like this one. positions are how far its points are to the right and up,
-- or nil for a face that is not flat.
---@param positions? any
function brush.find(image, uvs, positions)
  local pixels = to_pixels(image, uvs)

  for i = 0, 7 do
    local area = { points = {}, turns = i % 4, is_flipped = i > 3 }

    for k, pixel in pixels do
      local number = (k - 1 + area.turns) % #pixels + 1
      area.points[area.is_flipped and #pixels + 1 - number or number] = pixel
    end

    if positions and is_same_shape(brush.cut_out(area, image), positions) then return area end
    if positions == nil and is_upright(area.points) then return area end
  end

  return brush.from_uvs(image, uvs)
end

return brush
