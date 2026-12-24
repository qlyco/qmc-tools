local ui = include("libui")
local uiplus = include("libuiplus")
local undo = include("libundo")

local DEFAULT_TILE_SIZE = 16
local DEFAULT_WIDTH = 40
local DEFAULT_HEIGHT = 30
local LARGEST_SIZE = 256
local LARGEST_TILE_SIZE = 64
local MOST_TILES = 255
local CELL_SIZE = 2
local MASK_COUNT = 8
local SMALLEST_BLOCK = 7
local STATE_HEADER = "<I2I2"

local VIEW_TOP = 18
local VIEW_WIDTH = 298
local VIEW_HEIGHT = 172
local ICON_SIZE = 18
local ICONS_LEFT = 300
local ICONS_TOP = 20
local ICON_STEP = 20
local ZOOM_LEFT = 230
local TILES_LEFT = 1
local TILES_TOP = 192
local TILES_WIDTH = 290
local TILES_HEIGHT = 36
local ERASER_TOP = 201
local MASK_WIDTH = 32
local MASK_STEP = 34
local MASK_SUM_LEFT = 278

local PANEL_COLOR = 0
local BUTTON_COLOR = 1
local QUIET_COLOR = 2
local TEXT_COLOR = 3
local SAVE_COLOR = 17
local SELECTED_COLOR = 25
local MASK_COLORS = { 6, 22, 14, 19, 11, 30, 3, 8 }

local LEFT_BUTTON = 1
local RIGHT_BUTTON = 2
local PICKER = "Picker"
local MOVE = "Move"
local TOOLS = { "Pencil", "Square", "Fill", PICKER, MOVE }
local MODES = { "Tiles", "Masks" }
local SAVE_ICON = 7
local ERASER_ICON = 8

local icons = loadspr(appdir() .. "/icons.bmp", 16, 16)
local view = uiplus.view.new(0, VIEW_TOP, VIEW_WIDTH, VIEW_HEIGHT)

local path = args[1] and fullpath(args[1])
local folder = path and path:match("^(.*)/") or cwd()
local image_path = nil
local tile_width, tile_height = uiplus.read_size(args[3] or tostring(DEFAULT_TILE_SIZE))
---@type any
local sprites = nil
local tile_count = 0

local map = { width = 0, height = 0, tiles = buffer.create(0) }
local mode = "Tiles"
local tool = "Pencil"
local tool_before = tool
local brush_tile = nil
local brush_mask = 1
local first_tile_row = 0
local is_grid_shown = true

-- What the mouse does while a button is held down.
---@type any
local stroke = nil

local history = nil
local is_changed = false

local function is_on_map(column, row)
  return column >= 0 and row >= 0 and column < map.width and row < map.height
end

local function change_size(width, height)
  local old_map = map

  map = { width = width, height = height, tiles = buffer.create(width * height * CELL_SIZE) }

  for row = 0, math.min(height, old_map.height) - 1 do
    for column = 0, math.min(width, old_map.width) - 1 do
      settile(map, column, row, gettile(old_map, column, row))
    end
  end
end

-- Without a fitting tile size there are no sprites, but the image stays chosen.
local function load_image(new_path, width, height)
  local had_sprites = sprites ~= nil
  local is_ok, result = pcall(loadspr, new_path, width, height)

  image_path = new_path
  tile_width, tile_height = width, height
  first_tile_row = 0

  if not is_ok then
    sprites = nil
    tile_count = 0
    ui.toast((result:gsub("^.*/", "")))
    return
  end

  loadpalette(new_path)
  sprites = result
  tile_count = math.min(sprites.count, MOST_TILES)

  if not had_sprites or brush_tile and brush_tile >= tile_count then
    brush_tile = 0
  end
end

local function find_images()
  local names = {}

  if fstat(folder .. "/") ~= "folder" then
    return names
  end

  for _, name in ls(folder .. "/") do
    if name:lower():match("%.bmp$") then
      table.insert(names, name)
    end
  end

  return names
end

-- A map like town.qmap starts with town.bmp, if there is one.
local function open_image()
  local images = find_images()
  local same_name = path and path:gsub("^.*/", ""):gsub("%.%w+$", "") .. ".bmp"
  local name = table.find(images, same_name) and same_name or images[1]
  local first_path = args[2] and fullpath(args[2]) or name and folder .. "/" .. name

  if first_path then
    load_image(first_path, tile_width, tile_height)
  end
end

local function open_map()
  local is_new = path == nil or fstat(path) ~= "file"
  local width, height = uiplus.read_size(args[4] or "")

  if not is_new then
    map = loadmap(path)
  end

  width = width or is_new and DEFAULT_WIDTH or map.width
  height = height or is_new and DEFAULT_HEIGHT or map.height

  if math.min(width, height) < 1 or math.max(width, height) > LARGEST_SIZE then
    print("the map size must be 1x1 to " .. LARGEST_SIZE .. "x" .. LARGEST_SIZE)
    exit(1)
  end

  if width ~= map.width or height ~= map.height then
    change_size(width, height)
    is_changed = not is_new
  end
end

-- The size is part of it, so that changing the size can be undone too.
local function to_state()
  return string.pack(STATE_HEADER, map.width, map.height) .. buffer.tostring(map.tiles)
end

local function finish_change()
  undo.add(history, to_state())
  is_changed = true
end

local function change_history(direction)
  local state = direction(history)
  local width, height, start = string.unpack(STATE_HEADER, state)

  map = { width = width, height = height, tiles = buffer.fromstring(state:sub(start)) }
  is_changed = true
end

local function store_map(new_path)
  storemap(new_path, map)
  path = new_path
  is_changed = false
end

local function save(on_saved)
  uiplus.save(path, ".qmap", store_map, on_saved)
end

local function save_as()
  uiplus.save_box(path, ".qmap", store_map)
end

local function leave()
  if is_changed then
    uiplus.leave_box(save)
  else
    exit()
  end
end

local function choose_image()
  local choices = {}

  for _, name in find_images() do
    table.insert(choices, { name, function() load_image(folder .. "/" .. name, tile_width, tile_height) end })
  end

  if #choices > 0 then
    ui.menu(choices, 0, VIEW_TOP)
  else
    ui.toast("No .bmp file in this folder")
  end
end

local function choose_tile_size()
  uiplus.size_box("Tile size", tile_width, tile_height, LARGEST_TILE_SIZE, function(width, height)
    if image_path then
      load_image(image_path, width, height)
    else
      tile_width, tile_height = width, height
    end
  end)
end

local function choose_map_size()
  uiplus.size_box("Map size", map.width, map.height, LARGEST_SIZE, function(width, height)
    change_size(width, height)
    finish_change()
  end)
end

local function menu_choices()
  return {
    { "Undo", undo.has_back(history) and function() change_history(undo.back) end, "Ctrl Z" },
    { "Redo", undo.has_forward(history) and function() change_history(undo.forward) end, "Ctrl Y" },
    {},
    { "Image", choose_image, image_path and image_path:match("[^/]*$") or "none" },
    { "Tile size", choose_tile_size, tile_width .. "x" .. tile_height },
    { "Map size", choose_map_size, map.width .. "x" .. map.height },
    { is_grid_shown and "Hide grid" or "Show grid", function() is_grid_shown = not is_grid_shown end, "G" },
    {},
    { "Save as", save_as },
    { "Leave", leave, "Esc" },
  }
end

function _init()
  if tile_width == nil or tile_width < 1 or tile_height < 1 then
    print("usage: map <file> <image> <tile size> <map size>, like map town.qmap town.bmp 16x16 40x30")
    exit(1)
  end

  open_map()
  open_image()
  history = undo.new(to_state())
end

local function set_cell(column, row, is_erasing)
  local tile, mask = gettile(map, column, row)

  if mode == "Masks" then
    settile(map, column, row, tile, is_erasing and 0 or brush_mask)
  else
    settile(map, column, row, not is_erasing and brush_tile or nil, mask)
  end
end

local function draw_line(from_column, from_row, to_column, to_row, is_erasing)
  local steps = math.max(math.abs(to_column - from_column), math.abs(to_row - from_row), 1)

  for step = 0, steps do
    local part = step / steps
    local column = math.round(from_column + (to_column - from_column) * part)
    local row = math.round(from_row + (to_row - from_row) * part)

    set_cell(column, row, is_erasing)
  end
end

local function draw_square(from_column, from_row, to_column, to_row, is_erasing)
  for row = math.min(from_row, to_row), math.max(from_row, to_row) do
    for column = math.min(from_column, to_column), math.max(from_column, to_column) do
      set_cell(column, row, is_erasing)
    end
  end
end

-- Flood fill. It compares the tiles, also when it changes the masks.
-- https://en.wikipedia.org/wiki/Flood_fill#Moving_the_recursion_into_a_data_structure
local function fill_from(start_column, start_row, is_erasing)
  local old_tile = gettile(map, start_column, start_row)
  local waiting = { start_column, start_row }
  local is_done = {}

  while #waiting > 0 do
    local row, column = table.remove(waiting), table.remove(waiting)
    local number = row * map.width + column

    if is_on_map(column, row) and not is_done[number] and gettile(map, column, row) == old_tile then
      is_done[number] = true
      set_cell(column, row, is_erasing)

      for _, position in { column + 1, row, column - 1, row, column, row + 1, column, row - 1 } do
        table.insert(waiting, position)
      end
    end
  end
end

local function pick(column, row)
  local tile, mask = gettile(map, column, row)

  if mode == "Masks" then
    brush_mask = mask
  else
    brush_tile = tile
  end

  tool = tool_before
end

local function select_tool(new_tool)
  if new_tool == PICKER and tool ~= PICKER then
    tool_before = tool
  end

  tool = new_tool
end

local function mouse_cell()
  local mouse_x, mouse_y = mouse()
  local x, y = uiplus.view.position(view, mouse_x, mouse_y)

  return x // tile_width, y // tile_height
end

local function start_stroke(column, row, button)
  if tool == PICKER then
    if is_on_map(column, row) then
      pick(column, row)
    end

    return
  end

  stroke = {
    column = column,
    row = row,
    last_column = column,
    last_row = row,
    button = button,
    is_erasing = button == RIGHT_BUTTON,
    tiles = buffer.tostring(map.tiles),
  }

  if tool == "Fill" and is_on_map(column, row) then
    fill_from(column, row, stroke.is_erasing)
  end
end

local function continue_stroke(column, row)
  if tool == "Pencil" then
    draw_line(stroke.last_column, stroke.last_row, column, row, stroke.is_erasing)
  elseif tool == "Square" then
    buffer.writestring(map.tiles, 0, stroke.tiles)
    draw_square(stroke.column, stroke.row, column, row, stroke.is_erasing)
  end

  stroke.last_column, stroke.last_row = column, row
end

local function use_map()
  local column, row = mouse_cell()
  local _, _, buttons = mouse()

  if tool ~= MOVE and stroke == nil then
    for _, button in { LEFT_BUTTON, RIGHT_BUTTON } do
      if ui.pressed(view.x, view.y, view.width, view.height, button) then
        start_stroke(column, row, button)
        break
      end
    end
  end

  if stroke == nil then
    return
  elseif bit32.btest(buttons, stroke.button) then
    continue_stroke(column, row)
    return
  end

  if buffer.tostring(map.tiles) ~= stroke.tiles then
    finish_change()
  end

  stroke = nil
end

local function scroll(step_x, step_y)
  uiplus.view.scroll(view, step_x, step_y, map.width * tile_width, map.height * tile_height)
end

function _update()
  if ui.is_popup_open() then
    return
  end

  if key("ctrl") and keyp("s") then save() end
  if keyp("tab") then mode = mode == "Tiles" and "Masks" or "Tiles" end

  local step_x, step_y = tile_width * view.zoom // 2, tile_height * view.zoom // 2

  if key("left") then scroll(-step_x, 0) end
  if key("right") then scroll(step_x, 0) end
  if key("up") then scroll(0, -step_y) end
  if key("down") then scroll(0, step_y) end
end

local function find_bits(mask)
  local bits = {}

  for bit = 0, MASK_COUNT - 1 do
    if bit32.btest(mask, 2 ^ bit) then
      table.insert(bits, bit)
    end
  end

  return bits
end

-- A block in the center of the tile, with a stripe for each bit.
local function draw_mask(mask, x, y)
  local bits = find_bits(mask)
  local width = math.max(tile_width // 2, SMALLEST_BLOCK)
  local height = math.max(tile_height // 2, SMALLEST_BLOCK)
  local left, top = x + (tile_width - width) // 2, y + (tile_height - height) // 2

  fillrect(left - 1, top - 1, width + 2, height + 2, PANEL_COLOR)

  for i, bit in bits do
    local stripe_left, stripe_right = (i - 1) * width // #bits, i * width // #bits
    fillrect(left + stripe_left, top, stripe_right - stripe_left, height, MASK_COLORS[bit + 1])
  end
end

local function draw_masks()
  local left, top = uiplus.view.position(view, view.x, view.y)
  local right, bottom = uiplus.view.position(view, view.x + view.width, view.y + view.height)

  for row = top // tile_height, bottom // tile_height do
    for column = left // tile_width, right // tile_width do
      local _, mask = gettile(map, column, row)

      if mask > 0 then
        draw_mask(mask, column * tile_width, row * tile_height)
      end
    end
  end
end

local function draw_map()
  local column, row = mouse_cell()

  uiplus.view.start_drawing(view)

  if sprites then
    drawmap(map, sprites)
  end

  if mode == "Masks" then
    draw_masks()
  end

  uiplus.view.finish_drawing()

  if is_grid_shown then
    local width, height = map.width * tile_width, map.height * tile_height
    uiplus.view.draw_grid(view, width, height, tile_width, tile_height, BUTTON_COLOR)
  end

  if ui.is_over(view.x, view.y, view.width, view.height) and is_on_map(column, row) then
    uiplus.view.start_drawing(view)
    rect(column * tile_width, row * tile_height, tile_width, tile_height, TEXT_COLOR)
    uiplus.view.finish_drawing()
  end
end

local function draw_icons()
  for i, name in TOOLS do
    local y = ICONS_TOP + (i - 1) * ICON_STEP
    local options = { is_selected = name == tool, color = BUTTON_COLOR, hint = name }

    if ui.icon_button(icons, i - 1, ICONS_LEFT, y, ICON_SIZE, ICON_SIZE, options) then
      select_tool(name)
    end
  end

  for i, name in MODES do
    local y = ICONS_TOP + (#TOOLS + i) * ICON_STEP - ICON_SIZE // 2
    local options = { is_selected = name == mode, color = BUTTON_COLOR, hint = name }

    if ui.icon_button(icons, #TOOLS + i - 1, ICONS_LEFT, y, ICON_SIZE, ICON_SIZE, options) then
      mode = name
    end
  end
end

local function draw_tiles()
  local step_x, step_y = tile_width + 2, tile_height + 2
  local columns = math.max(1, TILES_WIDTH // step_x)
  local rows = math.max(1, TILES_HEIGHT // step_y)
  local all_rows = math.ceil(tile_count / columns)
  local _, _, _, wheel = mouse()

  if ui.is_over(0, TILES_TOP, VIEW_WIDTH, TILES_HEIGHT) then
    first_tile_row -= wheel
  end

  first_tile_row = ui.scroll_bar(first_tile_row, rows, all_rows, TILES_LEFT + TILES_WIDTH, TILES_TOP, TILES_HEIGHT)

  clip(TILES_LEFT, TILES_TOP, TILES_WIDTH, TILES_HEIGHT)

  for tile = first_tile_row * columns, math.min((first_tile_row + rows) * columns, tile_count) - 1 do
    local x = TILES_LEFT + tile % columns * step_x
    local y = TILES_TOP + (tile // columns - first_tile_row) * step_y

    drawspr(sprites, tile, x + 1, y + 1)

    if tile == brush_tile then
      rect(x, y, step_x, step_y, TEXT_COLOR)
    end

    if ui.pressed(x, y, step_x, step_y) then
      brush_tile = tile
    end
  end

  clip()

  local options = { is_selected = brush_tile == nil, color = BUTTON_COLOR, hint = "Eraser" }

  if ui.icon_button(icons, ERASER_ICON, ICONS_LEFT, ERASER_TOP, ICON_SIZE, ICON_SIZE, options) then
    brush_tile = nil
  end
end

-- The highest bit is at the left, like in a binary number.
local function draw_mask_switches()
  for i = 0, MASK_COUNT - 1 do
    local bit = MASK_COUNT - 1 - i
    local value = 2 ^ bit
    local x, y = TILES_LEFT + 1 + i * MASK_STEP, TILES_TOP + 2
    local is_on = bit32.btest(brush_mask, value)

    fillrect(x, y, MASK_WIDTH, MASK_WIDTH, is_on and SELECTED_COLOR or PANEL_COLOR)
    rect(x, y, MASK_WIDTH, MASK_WIDTH, is_on and TEXT_COLOR or BUTTON_COLOR)

    if is_on then
      fillrect(x + 4, y + 4, MASK_WIDTH - 8, 10, MASK_COLORS[bit + 1])
    else
      rect(x + 4, y + 4, MASK_WIDTH - 8, 10, MASK_COLORS[bit + 1])
    end

    ui.label(tostring(value), x, y + 18, MASK_WIDTH, 12, is_on and TEXT_COLOR or QUIET_COLOR)

    if ui.pressed(x, y, MASK_WIDTH, MASK_WIDTH) then
      brush_mask = bit32.bxor(brush_mask, value)
    end
  end

  text("=" .. brush_mask, MASK_SUM_LEFT, TILES_TOP + 12, TEXT_COLOR)
end

local function describe_mask(mask)
  local values = {}

  for _, bit in find_bits(mask) do
    table.insert(values, 1, tostring(2 ^ bit))
  end

  return "mask " .. mask .. (#values > 1 and " = " .. table.concat(values, " + ") or "")
end

local function draw_status()
  local column, row = mouse_cell()
  local place = ""

  if ui.is_over(view.x, view.y, view.width, view.height) and is_on_map(column, row) then
    local tile, mask = gettile(map, column, row)
    local content = mode == "Masks" and describe_mask(mask) or tile and "tile " .. tile or "empty"

    place = column .. ", " .. row .. "  " .. content
  end

  ui.status(tool, place)
end

function _draw()
  clear(PANEL_COLOR)
  ui.start()

  uiplus.view.use(view, map.width * tile_width, map.height * tile_height, tool == MOVE)
  use_map()
  draw_map()

  uiplus.title_bar(path, is_changed, menu_choices())
  uiplus.view.zoom_buttons(view, ZOOM_LEFT, 1)

  if ui.icon_button(icons, SAVE_ICON, ICONS_LEFT, 0, ICON_SIZE, ICON_SIZE, { color = SAVE_COLOR, hint = "Save" }) then
    save()
  end

  draw_icons()

  if mode == "Masks" then
    draw_mask_switches()
  else
    draw_tiles()
  end

  draw_status()
  ui.finish()
end
