local ui = include("ui.lua")
local undo = include("undo")

local LEFT = 120
local TOP = 8
local CANVAS_WIDTH = 512
local CANVAS_HEIGHT = 288
local SMALLEST_CELL = 2
local SMALLEST_CELL_WITH_GRID = 8

local STRIP_TOP = 300
local STRIP_HEIGHT = 34
local STRIP_GAP = 6
local STATUS_TOP = 336
local HELP_TOP = 348

local SWATCH_WIDTH = 26
local SWATCH_HEIGHT = 18
local SWATCH_COLUMNS = 4
local PANEL_LEFT = 4
local PANEL_WIDTH = 104
local TOOLS_TOP = 158
local TOOL_HEIGHT = 22
local TOOL_STEP = 25

local COLOR_COUNT = 32
local TRANSPARENT = 32
local BRUSH_SIZES = { 1, 2, 4 }
local TOOLS = { "Draw", "Line", "Square", "Circle", "Fill" }
local MESSAGE_FRAMES = 180
local RIGHT_BUTTON = 2

local BACKGROUND_COLOR = 1
local PANEL_COLOR = 0
local TEXT_COLOR = 3
local SAVE_COLOR = 17

local path = fullpath(args[1] or "/home/sprites.qspr")
local width = tonumber(args[2]) or 16
local height = tonumber(args[3]) or width
local cell = 0

local sprites = {}
local selected = 1
local brush_color = 6
local brush_size = 1
local tool_name = "Draw"
local is_solid = false
local is_shaping = false
local shape = { column = 0, row = 0, pixels_before = "" }
local history = nil
local needs_undo_step = false
local is_changed = false
local is_leaving = false
local is_canvas_outdated = true
local last_column, last_row = nil, nil
local message = ""
local message_frames = 0

local function say(text_to_show)
  message = text_to_show
  message_frames = MESSAGE_FRAMES
end

local function mark_changed()
  is_changed = true
  is_leaving = false
  needs_undo_step = true
end

local function is_on_canvas(column, row)
  return column >= 0 and row >= 0 and column < width and row < height
end

local function get_color(column, row)
  return buffer.readu8(sprites[selected], row * width + column)
end

local function set_color(column, row, new_color)
  buffer.writeu8(sprites[selected], row * width + column, new_color)
end

local function draw_cell(column, row)
  local x = LEFT + column * cell
  local y = TOP + row * cell
  local size = cell >= SMALLEST_CELL_WITH_GRID and cell - 1 or cell
  local cell_color = get_color(column, row)

  if cell_color < TRANSPARENT then
    fillrect(x, y, size, size, cell_color)
    return
  end

  local dot = math.max(1, cell // 4)

  fillrect(x, y, size, size, PANEL_COLOR)
  fillrect(x + (size - dot) // 2, y + (size - dot) // 2, dot, dot, BACKGROUND_COLOR)
end

local function select_sprite(number)
  selected = math.clamp(number, 1, #sprites)
  is_canvas_outdated = true
end

local function clear_sprite()
  buffer.fill(sprites[selected], 0, TRANSPARENT)
  is_canvas_outdated = true
end

local function add_sprite()
  table.insert(sprites, selected + 1, buffer.create(width * height))
  select_sprite(selected + 1)
  clear_sprite()
end

local function copy_sprite()
  local pixels = buffer.tostring(sprites[selected])

  table.insert(sprites, selected + 1, buffer.fromstring(pixels))
  select_sprite(selected + 1)
end

local function delete_sprite()
  if #sprites == 1 then
    clear_sprite()
    return
  end

  table.remove(sprites, selected)
  select_sprite(selected)
end

local function paint_at(column, row)
  local offset = (brush_size - 1) // 2

  for y = row - offset, row - offset + brush_size - 1 do
    for x = column - offset, column - offset + brush_size - 1 do
      if is_on_canvas(x, y) then
        set_color(x, y, brush_color)
        draw_cell(x, y)
      end
    end
  end
end

local function paint_line(from_column, from_row, to_column, to_row)
  local steps = math.max(math.abs(to_column - from_column), math.abs(to_row - from_row), 1)

  for step = 0, steps do
    local part = step / steps
    paint_at(
      math.round(from_column + (to_column - from_column) * part),
      math.round(from_row + (to_row - from_row) * part)
    )
  end
end

local function paint_square_or_circle(from_column, from_row, to_column, to_row)
  local left, right = math.min(from_column, to_column), math.max(from_column, to_column)
  local top, bottom = math.min(from_row, to_row), math.max(from_row, to_row)
  local middle_column, middle_row = (left + right) / 2, (top + bottom) / 2
  local radius_x, radius_y = (right - left + 1) / 2, (bottom - top + 1) / 2

  local function is_inside(column, row)
    if tool_name == "Circle" then
      return ((column - middle_column) / radius_x) ^ 2 + ((row - middle_row) / radius_y) ^ 2 <= 1
    end

    return column >= left and column <= right and row >= top and row <= bottom
  end

  for row = top, bottom do
    for column = left, right do
      local is_edge = not (is_inside(column - 1, row) and is_inside(column + 1, row))
        or not (is_inside(column, row - 1) and is_inside(column, row + 1))

      if is_inside(column, row) and (is_solid or is_edge) then
        paint_at(column, row)
      end
    end
  end
end

-- Shift makes the width and the height the same.
local function make_even(from_column, from_row, column, row)
  local size = math.max(math.abs(column - from_column), math.abs(row - from_row))

  return from_column + (column < from_column and -size or size), from_row + (row < from_row and -size or size)
end

local function paint_shape(column, row)
  buffer.writestring(sprites[selected], 0, shape.pixels_before)

  if tool_name == "Line" then
    paint_line(shape.column, shape.row, column, row)
  else
    if key("shift") then
      column, row = make_even(shape.column, shape.row, column, row)
    end

    paint_square_or_circle(shape.column, shape.row, column, row)
  end

  is_canvas_outdated = true
end

local function fill_from(column, row)
  local old_color = get_color(column, row)

  if old_color == brush_color then
    return
  end

  local waiting = { { column, row } }

  while #waiting > 0 do
    local place = table.remove(waiting)
    local x, y = place[1], place[2]

    if is_on_canvas(x, y) and get_color(x, y) == old_color then
      set_color(x, y, brush_color)
      table.insert(waiting, { x + 1, y })
      table.insert(waiting, { x - 1, y })
      table.insert(waiting, { x, y + 1 })
      table.insert(waiting, { x, y - 1 })
    end
  end

  is_canvas_outdated = true
end

local function take_state()
  local pixels = {}

  for i, sprite_pixels in sprites do
    pixels[i] = buffer.tostring(sprite_pixels)
  end

  return { pixels = pixels, selected = selected }
end

local function change_history(direction)
  local state = direction(history)

  if state then
    table.clear(sprites)

    for i, pixels in state.pixels do
      sprites[i] = buffer.fromstring(pixels)
    end

    select_sprite(state.selected)
    is_changed = true
    is_leaving = false
  end
end

local function save()
  local parts = {}

  for i, pixels in sprites do
    parts[i] = buffer.tostring(pixels)
  end

  local file = { width = width, height = height, pixels = table.concat(parts) }
  local is_ok = pcall(storesprites, path, file)

  is_changed = is_changed and not is_ok
  say(is_ok and "Saved" or "Cannot save")
end

local function load_sprites()
  local file = loadsprites(path, width, height)
  local size = file.width * file.height

  width, height = file.width, file.height

  for i = 1, file.count do
    local pixels = file.pixels:sub((i - 1) * size + 1, i * size)
    sprites[i] = buffer.fromstring(pixels)
  end
end

local function leave()
  if is_changed and not is_leaving then
    is_leaving = true
    say("Not saved! Esc again to leave")
    return
  end

  exit()
end

if fstat(path) == "file" then
  load_sprites()
end

cell = math.min(CANVAS_WIDTH // width, CANVAS_HEIGHT // height)

if cell < SMALLEST_CELL or width < 1 or height < 1 or width % 1 ~= 0 or height % 1 ~= 0 then
  print("usage: paint <file> <width> <height>, up to 256x144")
  exit(1)
end

if #sprites == 0 then
  sprites[1] = buffer.create(width * height)
  clear_sprite()
end

history = undo.new(take_state())

function _update()
  if keyp("escape") then leave() end

  if key("ctrl") then
    if keyp("s") then save() end
    if keyp("z") then change_history(undo.back) end
    if keyp("y") then change_history(undo.forward) end
  end

  if keyp("left") then select_sprite(selected - 1) end
  if keyp("right") then select_sprite(selected + 1) end

  message_frames = math.max(0, message_frames - 1)
end

local function mouse_cell()
  local x, y = mouse()

  return math.clamp((x - LEFT) // cell, 0, width - 1), math.clamp((y - TOP) // cell, 0, height - 1)
end

local function fill_with_mouse()
  if ui.pressed(LEFT, TOP, width * cell, height * cell) then
    fill_from(mouse_cell())
    mark_changed()
  end
end

local function draw_with_mouse()
  if not ui.held(LEFT, TOP, width * cell, height * cell) then
    last_column, last_row = nil, nil
    return
  end

  local column, row = mouse_cell()

  paint_line(last_column or column, last_row or row, column, row)
  last_column, last_row = column, row
  mark_changed()
end

local function shape_with_mouse()
  local column, row = mouse_cell()

  if ui.pressed(LEFT, TOP, width * cell, height * cell) then
    is_shaping = true
    shape = { column = column, row = row, pixels_before = buffer.tostring(sprites[selected]) }
  end

  if is_shaping then
    paint_shape(column, row)
    mark_changed()
  end

  if not ui.is_mouse_down() then
    is_shaping = false
  end
end

local function use_canvas()
  local canvas_width = width * cell
  local canvas_height = height * cell

  if ui.pressed(LEFT, TOP, canvas_width, canvas_height, RIGHT_BUTTON) then
    brush_color = math.min(get_color(mouse_cell()), TRANSPARENT)
  end

  if tool_name == "Fill" then
    fill_with_mouse()
  elseif tool_name == "Draw" then
    draw_with_mouse()
  else
    shape_with_mouse()
  end
end

local function draw_canvas()
  for row = 0, height - 1 do
    for column = 0, width - 1 do
      draw_cell(column, row)
    end
  end
end

local function draw_colors()
  fillrect(0, 0, LEFT - 8, 360, PANEL_COLOR)

  for number = 0, COLOR_COUNT - 1 do
    local x = PANEL_LEFT + number % SWATCH_COLUMNS * SWATCH_WIDTH
    local y = TOP + number // SWATCH_COLUMNS * SWATCH_HEIGHT

    fillrect(x, y, SWATCH_WIDTH - 2, SWATCH_HEIGHT - 2, number)

    if number == brush_color then
      rect(x - 1, y - 1, SWATCH_WIDTH, SWATCH_HEIGHT, TEXT_COLOR)
    end

    if ui.pressed(x, y, SWATCH_WIDTH, SWATCH_HEIGHT) then
      brush_color = number
    end
  end
end

local function tool(label, row, column, columns, options)
  local tool_width = (PANEL_WIDTH - (columns - 1) * 4) // columns
  local x = PANEL_LEFT + (column - 1) * (tool_width + 4)
  local y = TOOLS_TOP + (row - 1) * TOOL_STEP

  return ui.button(label, x, y, tool_width, TOOL_HEIGHT, options)
end

local function draw_tools()
  if tool("Transparent", 1, 1, 1, { is_selected = brush_color == TRANSPARENT }) then
    brush_color = TRANSPARENT
  end

  for i, size in BRUSH_SIZES do
    if tool(tostring(size), 2, i, 3, { is_selected = brush_size == size }) then
      brush_size = size
    end
  end

  for i, name in TOOLS do
    if tool(name, 3 + (i - 1) // 2, (i - 1) % 2 + 1, 2, { is_selected = tool_name == name }) then
      tool_name = name
    end
  end

  if tool("Solid", 5, 2, 2, { is_selected = is_solid }) then
    is_solid = not is_solid
  end

  if tool("New", 6, 1, 2) then
    add_sprite()
    mark_changed()
  end

  if tool("Copy", 6, 2, 2) then
    copy_sprite()
    mark_changed()
  end

  if tool("Clear", 7, 1, 2) then
    clear_sprite()
    mark_changed()
  end

  if tool("Delete", 7, 2, 2) then
    delete_sprite()
    mark_changed()
  end

  if tool("Save", 8, 1, 1, { color = SAVE_COLOR }) then
    save()
  end
end

local function draw_strip()
  local step = width + STRIP_GAP
  local sprites_per_page = CANVAS_WIDTH // step
  local first = (selected - 1) // sprites_per_page * sprites_per_page + 1
  local last = math.min(first + sprites_per_page - 1, #sprites)

  clip(LEFT, STRIP_TOP, CANVAS_WIDTH, STRIP_HEIGHT)

  for i = first, last do
    local x = LEFT + (i - first) * step
    local picture = { width = width, height = height, pixels = buffer.tostring(sprites[i]) }

    fillrect(x, STRIP_TOP, width + 2, height + 2, PANEL_COLOR)
    sprite(picture, 0, x + 1, STRIP_TOP + 1)

    if i == selected then
      rect(x, STRIP_TOP, width + 2, math.min(height + 2, STRIP_HEIGHT), TEXT_COLOR)
    end

    if ui.pressed(x, STRIP_TOP, step, STRIP_HEIGHT) then
      select_sprite(i)
    end
  end

  clip()
end

local function draw_status()
  local file = path .. " " .. width .. "x" .. height .. (is_changed and " *" or "")
  local help = "Sprite " .. selected - 1 .. "  Left/Right: change  Right click: color  Ctrl+Z/Y: undo"

  text(message_frames > 0 and message or file, LEFT, STATUS_TOP, TEXT_COLOR)
  text(help, LEFT, HELP_TOP, TEXT_COLOR)
end

function _draw()
  ui.start()

  if is_canvas_outdated then
    is_canvas_outdated = false
    clear(BACKGROUND_COLOR)
    draw_canvas()
  end

  use_canvas()
  draw_colors()
  draw_tools()

  fillrect(LEFT - 8, STRIP_TOP - 2, 528, 62, BACKGROUND_COLOR)
  draw_strip()
  draw_status()

  if needs_undo_step and not ui.is_mouse_down() then
    needs_undo_step = false
    undo.add(history, take_state())
  end
end
