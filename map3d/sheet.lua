-- The image with the selected area.
local ui = include("libui")
local uiplus = include("libuiplus")
local brush = include("brush.lua")

local LEFT = 1
local TOP = 179
local WIDTH = 270
local HEIGHT = 48
local BAR_SIZE = 8
local LINE_COLOR = 3
local CORNER_COLOR = 14
local LEFT_BUTTON = 1
local LARGEST_REACH = 3

local sheet = { TILE_SIZE = 8 }

local view = uiplus.view.new(LEFT, TOP, WIDTH, HEIGHT)
---@type any
local drag = nil

local function mouse_position()
  local x, y = mouse()

  return uiplus.view.position(view, x, y)
end

-- Where a corner is on the screen. The ones on the right and at the bottom are inside of the last pixel.
local function corner_position(area, number)
  local left, top, right, bottom = brush.range(area)
  local point = area.points[number]
  local x = view.x - view.scroll_x + point[1] * view.zoom
  local y = view.y - view.scroll_y + point[2] * view.zoom

  return 2 * point[1] > left + right and x - 1 or x, 2 * point[2] > top + bottom and y - 1 or y
end

-- Only from the inside, so a new area can start right next to this one.
local function find_corner(area)
  local x, y = mouse()
  local image_x, image_y = mouse_position()
  local left, top, right, bottom = brush.range(area)
  if image_x < left or image_x > math.max(right - 1, left) then return nil end
  if image_y < top or image_y > math.max(bottom - 1, top) then return nil end

  local reach = math.clamp(math.min(right - left, bottom - top) * view.zoom // 6, 1, LARGEST_REACH)

  for i = 1, #area.points do
    local corner_x, corner_y = corner_position(area, i)
    if math.max(math.abs(corner_x - x), math.abs(corner_y - y)) <= reach then return i end
  end

  return nil
end

-- https://en.wikipedia.org/wiki/Even%E2%80%93odd_rule
local function is_inside(area, x, y)
  local result = false

  -- The middle of the pixel is never on an edge.
  x, y = x + 0.5, y + 0.5

  for i, a in area.points do
    local b = area.points[i % #area.points + 1]
    local is_crossed = (a[2] > y) ~= (b[2] > y) and x < (b[1] - a[1]) * (y - a[2]) / (b[2] - a[2]) + a[1]
    if is_crossed then result = not result end
  end

  return result
end

local function with_points(area, points)
  return { points = points, turns = area.turns, is_flipped = area.is_flipped }
end

local function move_corner(image, area, corner, x, y)
  local points = table.clone(area.points)

  for number, point in points do
    if point[1] == corner[1] and point[2] == corner[2] then
      points[number] = { math.clamp(point[1] + x, 0, image.width), math.clamp(point[2] + y, 0, image.height) }

      -- Only one of two points at the same place comes off.
      break
    end
  end

  return with_points(area, points)
end

local function move_area(area, x, y)
  local points = {}

  for number, point in area.points do points[number] = { point[1] + x, point[2] + y } end

  return with_points(area, points)
end

-- Limits a movement, so that nothing leaves the image.
local function limit_movement(image, areas, x, y)
  for _, area in areas do
    local left, top, right, bottom = brush.range(area)
    x, y = math.clamp(x, -left, image.width - right), math.clamp(y, -top, image.height - bottom)
  end

  return x, y
end

local function area_between(image, x1, y1, x2, y2, is_triangle)
  local left, right = math.min(x1, x2), math.max(x1, x2) + 1
  local top, bottom = math.min(y1, y2), math.max(y1, y2) + 1

  left, top = math.max(left, 0), math.max(top, 0)

  return brush.new(left, top, math.min(right, image.width) - left, math.min(bottom, image.height) - top, is_triangle)
end

function sheet.tile_at(image, x, y, is_triangle)
  local left, top = x // sheet.TILE_SIZE * sheet.TILE_SIZE, y // sheet.TILE_SIZE * sheet.TILE_SIZE

  return area_between(image, left, top, left + sheet.TILE_SIZE - 1, top + sheet.TILE_SIZE - 1, is_triangle)
end

function sheet.is_held()
  return drag ~= nil
end

function sheet.is_dragging()
  return drag ~= nil and drag.has_moved
end

local function is_pressed()
  return ui.pressed(view.x, view.y, view.width, view.height)
end

-- How far the mouse went since the button was pressed. A corner that is dropped on the last pixel
-- in another corner of the area goes around that pixel.
local function drag_movement(x, y)
  local moved_x, moved_y = x - drag.x, y - drag.y

  drag.has_moved = drag.has_moved or moved_x ~= 0 or moved_y ~= 0

  if drag.corner == nil then return moved_x, moved_y end

  local left, top, right, bottom = brush.range(drag.area)
  local is_at_side = x == left or x == right - 1
  local is_at_end = y == top or y == bottom - 1

  if is_at_side and is_at_end and right - left > 1 and bottom - top > 1 then
    moved_x = (x == left and left or right) - drag.corner[1]
    moved_y = (y == top and top or bottom) - drag.corner[2]
  end

  return moved_x, moved_y
end

local function is_released()
  local _, _, buttons = mouse()

  return not bit32.btest(buttons, LEFT_BUTTON)
end

-- What gets drawn next. A corner moves alone, the middle moves everything, and a drag next to it
-- starts a new area. A click selects a tile.
function sheet.choose(image, area)
  local x, y = mouse_position()

  local is_in_image = x >= 0 and y >= 0 and x < image.width and y < image.height

  if is_in_image and is_pressed() then
    local number = find_corner(area)
    drag = { x = x, y = y, area = area, corner = area.points[number], is_inside = is_inside(area, x, y) }
  end

  if drag == nil then return area end

  local moved_x, moved_y = drag_movement(x, y)

  if drag.has_moved and drag.corner then
    area = move_corner(image, drag.area, drag.corner, moved_x, moved_y)
  elseif drag.has_moved and drag.is_inside then
    area = move_area(drag.area, limit_movement(image, { drag.area }, moved_x, moved_y))
  elseif drag.has_moved then
    area = area_between(image, drag.x, drag.y, x, y, brush.is_triangle(area))
  end

  if is_released() then
    if not drag.has_moved then area = sheet.tile_at(image, x, y, brush.is_triangle(area)) end
    drag = nil
  end

  return area
end

-- Returns the number of the area under the mouse, and its corner. Chosen ones come first, then the ones on top.
local function find_area(areas, chosen, x, y)
  for _, must_be_chosen in { true, false } do
    for i = #areas, 1, -1 do
      local number = find_corner(areas[i])
      if number and (chosen[i] or not must_be_chosen) then return i, areas[i].points[number] end
    end

    for i = #areas, 1, -1 do
      if is_inside(areas[i], x, y) and (chosen[i] or not must_be_chosen) then return i end
    end
  end

  return nil
end

local function choose_between(areas, chosen, x1, y1, x2, y2)
  local left, right, top, bottom = math.min(x1, x2), math.max(x1, x2) + 1, math.min(y1, y2), math.max(y1, y2) + 1
  local result = table.clone(chosen)

  for i, area in areas do
    local area_left, area_top, area_right, area_bottom = brush.range(area)
    local x, y = (area_left + area_right) / 2, (area_top + area_bottom) / 2
    if x >= left and x <= right and y >= top and y <= bottom then result[i] = true end
  end

  return result
end

local function move_chosen(image, x, y)
  local areas, moved = table.clone(drag.areas), {}

  for i in drag.chosen do table.insert(moved, areas[i]) end

  if drag.corner == nil then x, y = limit_movement(image, moved, x, y) end

  for i in drag.chosen do
    areas[i] = drag.corner and move_corner(image, areas[i], drag.corner, x, y) or move_area(areas[i], x, y)
  end

  return areas
end

-- The areas of faces that exist already. chosen has the numbers of the ones that move.
function sheet.edit(image, areas, chosen)
  local x, y = mouse_position()

  if is_pressed() then
    local i, corner = find_area(areas, chosen, x, y)

    if i == nil or not chosen[i] then chosen = key("shift") and table.clone(chosen) or {} end
    if i then chosen[i] = true end

    drag = { x = x, y = y, areas = areas, area = areas[i], chosen = chosen, corner = corner, is_box = i == nil }
  end

  if drag == nil then return areas, chosen end

  local moved_x, moved_y = drag_movement(x, y)

  if drag.has_moved and not drag.is_box then areas = move_chosen(image, moved_x, moved_y) end

  if is_released() then
    if drag.has_moved and drag.is_box then chosen = choose_between(areas, chosen, drag.x, drag.y, x, y) end
    drag = nil
  end

  return areas, chosen
end

-- Zooms and scrolls like in the 3D view. The bars do the same without a middle button.
function sheet.scroll(image)
  view.height = image.width * view.zoom > WIDTH and HEIGHT - BAR_SIZE or HEIGHT
  uiplus.view.use(view, image.width, image.height)

  if image.width * view.zoom > WIDTH then
    view.scroll_x = ui.wide_scroll_bar(view.scroll_x, WIDTH, image.width * view.zoom, LEFT, TOP + view.height, WIDTH)
  end

  if image.height * view.zoom > view.height then
    view.scroll_y = ui.scroll_bar(view.scroll_y, view.height, image.height * view.zoom, LEFT + WIDTH, TOP, HEIGHT)
  end
end

local function draw_area(area, color)
  for i = 1, #area.points do
    local x1, y1 = corner_position(area, i)
    local x2, y2 = corner_position(area, i % #area.points + 1)
    line(x1, y1, x2, y2, color)
  end
end

local function draw_box()
  local x1, y1 = view.x - view.scroll_x + drag.x * view.zoom, view.y - view.scroll_y + drag.y * view.zoom
  local x2, y2 = mouse()

  rect(math.min(x1, x2), math.min(y1, y2), math.abs(x2 - x1) + 1, math.abs(y2 - y1) + 1, CORNER_COLOR)
end

function sheet.draw(image, areas, chosen)
  uiplus.view.start_drawing(view)
  drawspr(image.texture, 0, 0, 0)
  uiplus.view.finish_drawing()
  clip(view.x, view.y, view.width, view.height)

  for i, area in areas do
    if not chosen[i] then draw_area(area, CORNER_COLOR) end
  end

  for i in chosen do draw_area(areas[i], LINE_COLOR) end

  if drag and drag.is_box then
    draw_box()
  elseif drag == nil or drag.corner then
    for _, area in areas do
      local number = find_corner(area)

      if number then
        local x, y = corner_position(area, number)
        fillrect(x - 1, y - 1, 3, 3, CORNER_COLOR)
        break
      end
    end
  end

  clip()
end

return sheet
