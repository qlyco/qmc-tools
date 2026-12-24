local ui = include("ui.lua")
local undo = include("undo")

local LEFT = 160
local TOP = 8
local VIEW_WIDTH = 472
local VIEW_HEIGHT = 312
local PANEL_LEFT = 8
local PANEL_WIDTH = 144
local BUTTON_HEIGHT = 20
local TOOLS_TOP = 34
local PALETTE_TOP = 64
local PALETTE_HEIGHT = 256
local SAVE_TOP = 330
local STATUS_TOP = 326
local HELP_TOP = 342

local DEFAULT_WIDTH = 40
local DEFAULT_HEIGHT = 23
local LARGEST_SIZE = 256
local MOST_TILES = 255
local PLACE_SIZE = 2
local MASK_COUNT = 8
local MASK_STEP = 30
local TOOLS = { "Draw", "Square", "Fill" }
local MESSAGE_FRAMES = 180
local RIGHT_BUTTON = 2

local BACKGROUND_COLOR = 1
local PANEL_COLOR = 0
local TEXT_COLOR = 3
local QUIET_COLOR = 2
local SAVE_COLOR = 17
local MASK_COLORS = { 6, 22, 14, 19, 11, 30, 3, 8 }

if args[2] == nil then
  print("usage: map <file> <sprites> <width> <height>")
  exit(1)
end

local path = fullpath(args[1])
local sprites = loadsprites(args[2])
local tile_width, tile_height = sprites.width, sprites.height
local tile_count = math.min(sprites.count, MOST_TILES)

local map = { width = 0, height = 0, tiles = buffer.create(0) }
local is_mask_mode = false
local tool_name = "Draw"
local brush_tile = nil
local brush_mask = 1
local scroll_x, scroll_y = 0, 0
local first_palette_row = 0
local last_column, last_row = nil, nil
local is_squaring = false
local square = { column = 0, row = 0, tiles_before = "" }

local history = nil
local needs_undo_step = false
local is_changed = false
local is_leaving = false
local message = ""
local message_frames = 0

local function say(text_to_show)
  message = text_to_show
  message_frames = MESSAGE_FRAMES
end

local function mark_changed()
  is_changed = true
  is_leaving = false
end

local function is_on_map(column, row)
  return column >= 0 and row >= 0 and column < map.width and row < map.height
end

local function make_map(width, height)
  return { width = width, height = height, tiles = buffer.create(width * height * PLACE_SIZE) }
end

local function resize(width, height)
  local old_map = map

  map = make_map(width, height)

  for row = 0, math.min(height, old_map.height) - 1 do
    for column = 0, math.min(width, old_map.width) - 1 do
      settile(map, column, row, gettile(old_map, column, row))
    end
  end
end

local function open_map()
  local width, height = tonumber(args[3]), tonumber(args[4])

  local is_new = fstat(path) ~= "file"

  if not is_new then
    map = loadmap(path)
  else
    width, height = width or DEFAULT_WIDTH, height or width or DEFAULT_HEIGHT
  end

  width, height = width or map.width, height or map.height

  if math.min(width, height) < 1 or math.max(width, height) > LARGEST_SIZE or width % 1 + height % 1 > 0 then
    print("map size must be 1x1 to 256x256")
    exit(1)
  end

  if width ~= map.width or height ~= map.height then
    resize(width, height)
    is_changed = not is_new
  end
end

local function paint_at(column, row)
  local tile, mask = gettile(map, column, row)

  if is_mask_mode then
    settile(map, column, row, tile, brush_mask)
  else
    settile(map, column, row, brush_tile, mask)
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

local function paint_square(column, row)
  buffer.writestring(map.tiles, 0, square.tiles_before)

  for y = math.min(row, square.row), math.max(row, square.row) do
    for x = math.min(column, square.column), math.max(column, square.column) do
      paint_at(x, y)
    end
  end
end

-- Fills all connected places with the same tile, also when it changes the masks.
local function fill_from(column, row)
  local old_tile = gettile(map, column, row)
  local waiting = { { column, row } }
  local is_done = {}

  while #waiting > 0 do
    local place = table.remove(waiting)
    local x, y = place[1], place[2]
    local number = y * map.width + x

    if is_on_map(x, y) and not is_done[number] and gettile(map, x, y) == old_tile then
      is_done[number] = true
      paint_at(x, y)
      table.insert(waiting, { x + 1, y })
      table.insert(waiting, { x - 1, y })
      table.insert(waiting, { x, y + 1 })
      table.insert(waiting, { x, y - 1 })
    end
  end
end

local function change_history(direction)
  local state = direction(history)

  if state then
    map.tiles = buffer.fromstring(state)
    mark_changed()
  end
end

local function save()
  local is_ok = pcall(storemap, path, map)

  is_changed = is_changed and not is_ok
  say(is_ok and "Saved" or "Cannot save")
end

local function leave()
  if is_changed and not is_leaving then
    is_leaving = true
    say("Not saved! Esc again to leave")
    return
  end

  exit()
end

open_map()
brush_tile = 0
history = undo.new(buffer.tostring(map.tiles))

local function scroll(step_x, step_y)
  scroll_x = math.clamp(scroll_x + step_x, 0, math.max(0, map.width * tile_width - VIEW_WIDTH))
  scroll_y = math.clamp(scroll_y + step_y, 0, math.max(0, map.height * tile_height - VIEW_HEIGHT))
end

function _update()
  if keyp("escape") then leave() end

  if key("ctrl") then
    if keyp("s") then save() end
    if keyp("z") then change_history(undo.back) end
    if keyp("y") then change_history(undo.forward) end
  end

  if keyp("tab") then is_mask_mode = not is_mask_mode end
  if key("left") then scroll(-tile_width / 2, 0) end
  if key("right") then scroll(tile_width / 2, 0) end
  if key("up") then scroll(0, -tile_height / 2) end
  if key("down") then scroll(0, tile_height / 2) end

  message_frames = math.max(0, message_frames - 1)
end

local function view_size()
  return math.min(VIEW_WIDTH, map.width * tile_width), math.min(VIEW_HEIGHT, map.height * tile_height)
end

local function mouse_place()
  local x, y = mouse()
  local column = (x - LEFT + scroll_x) // tile_width
  local row = (y - TOP + scroll_y) // tile_height

  return math.clamp(column, 0, map.width - 1), math.clamp(row, 0, map.height - 1)
end

local function draw_with_mouse(is_held)
  if not is_held then
    last_column, last_row = nil, nil
    return
  end

  local column, row = mouse_place()

  paint_line(last_column or column, last_row or row, column, row)
  last_column, last_row = column, row
  needs_undo_step = true
end

local function square_with_mouse(is_pressed)
  local column, row = mouse_place()

  if is_pressed then
    is_squaring = true
    square = { column = column, row = row, tiles_before = buffer.tostring(map.tiles) }
  end

  if is_squaring then
    paint_square(column, row)
    needs_undo_step = true
  end

  if not ui.is_mouse_down() then
    is_squaring = false
  end
end

local function use_map()
  local width, height = view_size()
  local is_pressed = ui.pressed(LEFT, TOP, width, height)

  if ui.pressed(LEFT, TOP, width, height, RIGHT_BUTTON) then
    local tile, mask = gettile(map, mouse_place())

    if is_mask_mode then brush_mask = mask else brush_tile = tile end
  end

  if tool_name == "Draw" then
    draw_with_mouse(ui.held(LEFT, TOP, width, height) ~= nil)
  elseif tool_name == "Square" then
    square_with_mouse(is_pressed)
  elseif is_pressed then
    fill_from(mouse_place())
    needs_undo_step = true
  end

  if needs_undo_step then
    mark_changed()
  end
end

-- A block in the middle of the tile, with one stripe for each value of the mask.
local function draw_mask(mask, x, y)
  local colors = {}

  for i, mask_color in MASK_COLORS do
    if bit32.btest(mask, 2 ^ (i - 1)) then
      table.insert(colors, mask_color)
    end
  end

  local block_width, block_height = tile_width // 2, tile_height // 2
  local left, top = x + tile_width // 4, y + tile_height // 4

  for i, mask_color in colors do
    local stripe_left = (i - 1) * block_width // #colors
    local stripe_right = i * block_width // #colors

    fillrect(left + stripe_left, top, stripe_right - stripe_left, block_height, mask_color)
  end

  rect(left - 1, top - 1, block_width + 2, block_height + 2, PANEL_COLOR)
end

local function draw_masks()
  local width, height = view_size()

  for row = scroll_y // tile_height, (scroll_y + height - 1) // tile_height do
    for column = scroll_x // tile_width, (scroll_x + width - 1) // tile_width do
      local _, mask = gettile(map, column, row)

      if mask > 0 then
        draw_mask(mask, column * tile_width, row * tile_height)
      end
    end
  end
end

local function draw_map()
  local width, height = view_size()
  local mouse_x, mouse_y = mouse()
  local is_over = mouse_x >= LEFT and mouse_y >= TOP and mouse_x < LEFT + width and mouse_y < TOP + height

  clip(LEFT, TOP, width, height)
  camera(scroll_x - LEFT, scroll_y - TOP)
  fillrect(scroll_x, scroll_y, width, height, PANEL_COLOR)
  drawmap(map, sprites)

  if is_mask_mode then
    draw_masks()
  end

  if is_over then
    local column, row = mouse_place()
    rect(column * tile_width, row * tile_height, tile_width, tile_height, TEXT_COLOR)
  end

  camera()
  clip()
end

local function draw_tiles()
  local step_x, step_y = tile_width + 2, tile_height + 2
  local columns = math.max(1, PANEL_WIDTH // step_x)
  local rows = PALETTE_HEIGHT // step_y
  local last_row_number = tile_count // columns
  local mouse_x, _, _, wheel = mouse()

  if mouse_x < LEFT then
    first_palette_row = math.clamp(first_palette_row - wheel, 0, math.max(0, last_row_number - rows + 1))
  end

  clip(PANEL_LEFT, PALETTE_TOP, PANEL_WIDTH, PALETTE_HEIGHT)

  -- The first one is the empty tile.
  for i = first_palette_row * columns, math.min((first_palette_row + rows) * columns - 1, tile_count) do
    local x = PANEL_LEFT + i % columns * step_x
    local y = PALETTE_TOP + (i // columns - first_palette_row) * step_y
    local tile = i > 0 and i - 1 or nil

    if tile then
      sprite(sprites, tile, x + 1, y + 1)
    else
      rect(x + 3, y + 3, tile_width - 4, tile_height - 4, QUIET_COLOR)
    end

    if tile == brush_tile then
      rect(x, y, step_x, step_y, TEXT_COLOR)
    end

    if ui.pressed(x, y, step_x, step_y) then
      brush_tile = tile
    end
  end

  clip()
end

local function draw_mask_buttons()
  for i = 0, MASK_COUNT - 1 do
    local value = 2 ^ i
    local y = PALETTE_TOP + i * MASK_STEP
    local options = { is_selected = bit32.btest(brush_mask, value) }

    fillrect(PANEL_LEFT, y, 16, BUTTON_HEIGHT, MASK_COLORS[i + 1])

    if ui.button(tostring(value), PANEL_LEFT + 24, y, PANEL_WIDTH - 24, BUTTON_HEIGHT, options) then
      brush_mask = bit32.bxor(brush_mask, value)
    end
  end
end

local function draw_panel()
  fillrect(0, 0, LEFT - 4, 360, PANEL_COLOR)

  if ui.button("Tiles", PANEL_LEFT, TOP, 70, BUTTON_HEIGHT, { is_selected = not is_mask_mode }) then
    is_mask_mode = false
  end

  if ui.button("Masks", PANEL_LEFT + 74, TOP, 70, BUTTON_HEIGHT, { is_selected = is_mask_mode }) then
    is_mask_mode = true
  end

  for i, name in TOOLS do
    local x = PANEL_LEFT + (i - 1) * 49

    if ui.button(name, x, TOOLS_TOP, 46, BUTTON_HEIGHT, { is_selected = tool_name == name }) then
      tool_name = name
    end
  end

  if is_mask_mode then
    draw_mask_buttons()
  else
    draw_tiles()
  end

  if ui.button("Save", PANEL_LEFT, SAVE_TOP, PANEL_WIDTH, BUTTON_HEIGHT, { color = SAVE_COLOR }) then
    save()
  end
end

local function draw_status()
  local column, row = mouse_place()
  local tile, mask = gettile(map, column, row)
  local file = path:match("[^/]+$") .. " " .. map.width .. "x" .. map.height .. (is_changed and " *" or "")
  local place = string.format("%d, %d  tile %s  mask %d", column, row, tile or "-", mask)

  text(message_frames > 0 and message or file, LEFT, STATUS_TOP, TEXT_COLOR)
  text(place, 632 - #place * 8, STATUS_TOP, TEXT_COLOR)
  text("Arrows: scroll  Tab: tiles or masks  Right click: choose", LEFT, HELP_TOP, QUIET_COLOR)
end

function _draw()
  clear(BACKGROUND_COLOR)
  ui.start()

  use_map()
  draw_map()
  draw_panel()
  draw_status()

  if needs_undo_step and not ui.is_mouse_down() then
    needs_undo_step = false
    undo.add(history, buffer.tostring(map.tiles))
  end
end
