local ui = include("libui")
local uiplus = include("libuiplus")
local undo = include("libundo")
local pictures = include("picture.lua")

local DEFAULT_SIZE = 128
local DEFAULT_GRID_SIZE = 16
local LARGEST_SIZE = 512
local UNDO_BYTES = 16 * 1024 * 1024
local MOST_UNDO_STATES = 100
local SCROLL_STEP = 4

local VIEW_TOP = 18
local VIEW_WIDTH = 298
local VIEW_HEIGHT = 180
local ICON_SIZE = 18
local TOOLS_LEFT = 300
local TOOLS_TOP = 20
local TOOL_STEP = 20
local BRUSH_TOP = 166
local ZOOM_LEFT = 230
local SWATCHES_LEFT = 2
local SWATCHES_TOP = 201
local SWATCH_WIDTH = 17
local SWATCH_HEIGHT = 12
local SWATCHES_PER_ROW = 16
local SHADES = 4
local TRANSPARENT_HEIGHT = 25
local SWATCH_CHECKER_SCALE = 3

local PANEL_COLOR = 0
local BUTTON_COLOR = 1
local GRID_COLOR = 2
local TEXT_COLOR = 3
local SAVE_COLOR = 17
local SELECTION_COLOR = 14
local TRANSPARENT = pictures.TRANSPARENT

local LEFT_BUTTON = 1
local RIGHT_BUTTON = 2
local BRUSH_SIZES = { 1, 2, 4 }
local SAVE_ICON = 7
local TOOLS = {
  { name = "Pencil", icon = 0 },
  { name = "Line", icon = 1, draw = pictures.draw_line },
  { name = "Square", icon = 2, filled_icon = 8, draw = pictures.draw_square },
  { name = "Circle", icon = 3, filled_icon = 9, draw = pictures.draw_circle },
  { name = "Fill", icon = 4 },
  { name = "Select", icon = 5 },
  { name = "Move", icon = 6 },
}

local icons = loadspr(appdir() .. "/icons.bmp", 16, 16)
local checker = loadspr(appdir() .. "/checker.bmp")
local view = uiplus.view.new(0, VIEW_TOP, VIEW_WIDTH, VIEW_HEIGHT)

local path = args[1] and fullpath(args[1])
local grid_width, grid_height = uiplus.read_size(args[2] or tostring(DEFAULT_GRID_SIZE))
local is_grid_shown = true
---@type any
local picture = nil
---@type any
local shown_picture = nil
local tool = TOOLS[1]
local brush_color = 6
local brush_size = 1

-- What the mouse does while a button is held down.
---@type any
local stroke = nil
---@type any
local selection = nil
-- The selected pixels while they are above the picture, and the picture below them.
---@type any
local floating = nil
local clipboard = nil

local history = nil
local is_changed = false

local function update_shown_picture()
  shown_picture = { width = picture.width, height = picture.height, pixels = buffer.tostring(picture.pixels) }
end

local function start_history()
  local most_states = math.clamp(UNDO_BYTES // (picture.width * picture.height), 2, MOST_UNDO_STATES)

  update_shown_picture()
  history = undo.new(shown_picture, most_states)
end

local function finish_change()
  update_shown_picture()
  undo.add(history, shown_picture)
  is_changed = true
end

local function change_history(direction)
  local state = direction(history)

  picture = { width = state.width, height = state.height, pixels = buffer.fromstring(state.pixels) }
  shown_picture = state
  floating = nil
  is_changed = true
end

local function store_picture(new_path)
  storespr(new_path, shown_picture)
  path = new_path
  is_changed = false
end

local function save(on_saved)
  uiplus.save(path, ".bmp", store_picture, on_saved)
end

local function save_as()
  uiplus.save_box(path, ".bmp", store_picture)
end

local function leave()
  if is_changed then
    uiplus.leave_box(save)
  else
    exit()
  end
end

local function resize(width, height)
  picture = pictures.copy(picture, { x = 0, y = 0, width = width, height = height })
  selection, floating = nil, nil
  finish_change()
end

local function cell_at(x, y)
  local left, top = x // grid_width * grid_width, y // grid_height * grid_height

  return { x = left, y = top, width = grid_width, height = grid_height }
end

local function area_between(x1, y1, x2, y2)
  return { x = math.min(x1, x2), y = math.min(y1, y2), width = math.abs(x2 - x1) + 1, height = math.abs(y2 - y1) + 1 }
end

local function is_in_area(area, x, y)
  return area ~= nil and x >= area.x and y >= area.y and x < area.x + area.width and y < area.y + area.height
end

local function place_floating()
  picture = pictures.clone(floating.picture)
  pictures.paste(picture, floating.part, selection.x, selection.y)
end

local function lift_selection()
  floating = { part = pictures.copy(picture, selection), picture = pictures.clone(picture) }
  pictures.clear(floating.picture, selection)
end

local function copy_selection()
  if selection then
    clipboard = pictures.copy(picture, selection)
  end
end

local function delete_selection()
  if selection then
    if floating then
      picture = pictures.clone(floating.picture)
    else
      pictures.clear(picture, selection)
    end

    floating = nil
    finish_change()
  end
end

local function select_tool(new_tool)
  if new_tool == tool and tool.filled_icon then
    tool.is_filled = not tool.is_filled
  end

  tool = new_tool
  selection, floating = nil, nil
end

-- Pastes at the selection, or at the first cell that is visible.
local function paste()
  if clipboard == nil then
    return
  end

  local x, y = uiplus.view.position(view, view.x, view.y)
  local place = selection or cell_at(math.max(x, 0), math.max(y, 0))

  select_tool(TOOLS[6])
  selection = { x = place.x, y = place.y, width = clipboard.width, height = clipboard.height }
  floating = { part = clipboard, picture = pictures.clone(picture) }
  place_floating()
  finish_change()
end

local function toggle_grid()
  is_grid_shown = not is_grid_shown
end

local function menu_choices()
  return {
    { "Undo", undo.has_back(history) and function() change_history(undo.back) end, "Ctrl Z" },
    { "Redo", undo.has_forward(history) and function() change_history(undo.forward) end, "Ctrl Y" },
    {},
    {
      "Picture size",
      function() uiplus.size_box("Picture size", picture.width, picture.height, LARGEST_SIZE, resize) end,
      picture.width .. "x" .. picture.height,
    },
    {
      "Grid size",
      function()
        uiplus.size_box("Grid size", grid_width, grid_height, LARGEST_SIZE, function(width, height)
          grid_width, grid_height = width, height
        end)
      end,
      grid_width .. "x" .. grid_height,
    },
    { is_grid_shown and "Hide grid" or "Show grid", toggle_grid, "G" },
    {},
    { "Save as", save_as },
    { "Leave", leave, "Esc" },
  }
end

function _init()
  if grid_width == nil or grid_width < 1 or grid_height < 1 then
    print("usage: paint <file> <grid size>, like paint town.bmp 16x16")
    exit(1)
  end

  if path and fstat(path) == "file" then
    local file = loadspr(path)

    loadpalette(path)
    picture = { width = file.width, height = file.height, pixels = buffer.fromstring(file.pixels) }
  else
    picture = pictures.new(DEFAULT_SIZE, DEFAULT_SIZE)
  end

  start_history()
  uiplus.view.fit(view, picture.width, picture.height)
end

-- Ctrl+C copies.
function _break()
  copy_selection()
end

function _update()
  if ui.is_popup_open() then
    return
  end

  if key("ctrl") then
    if keyp("s") then save() end
    if keyp("v") then paste() end

    if keyp("x") then
      copy_selection()
      delete_selection()
    end
  end

  if keyp("delete") then delete_selection() end

  local step = SCROLL_STEP * view.zoom

  if key("left") then uiplus.view.scroll(view, -step, 0, picture.width, picture.height) end
  if key("right") then uiplus.view.scroll(view, step, 0, picture.width, picture.height) end
  if key("up") then uiplus.view.scroll(view, 0, -step, picture.width, picture.height) end
  if key("down") then uiplus.view.scroll(view, 0, step, picture.width, picture.height) end
end

local function start_stroke(x, y, button)
  stroke = {
    x = x,
    y = y,
    last_x = x,
    last_y = y,
    button = button,
    color = button == RIGHT_BUTTON and TRANSPARENT or brush_color,
    picture = tool.draw and pictures.clone(picture),
    old_pixels = shown_picture.pixels,
  }

  if tool.name == "Fill" and pictures.is_inside(picture, x, y) then
    local whole_picture = { x = 0, y = 0, width = picture.width, height = picture.height }

    pictures.fill(picture, x, y, stroke.color, is_grid_shown and cell_at(x, y) or whole_picture)
  elseif tool.name == "Select" and is_in_area(selection, x, y) then
    stroke.selection = table.clone(selection)
  end
end

-- Shift makes the width and the height the same.
local function make_even(x, y)
  local size = math.max(math.abs(x - stroke.x), math.abs(y - stroke.y))

  return stroke.x + (x < stroke.x and -size or size), stroke.y + (y < stroke.y and -size or size)
end

local function continue_shape(x, y)
  if key("shift") and tool.filled_icon then
    x, y = make_even(x, y)
  end

  picture = pictures.clone(stroke.picture)
  tool.draw(picture, stroke.x, stroke.y, x, y, stroke.color, brush_size, tool.is_filled)
end

local function continue_selection(x, y)
  local has_moved = x ~= stroke.last_x or y ~= stroke.last_y

  if stroke.selection and has_moved then
    if floating == nil then
      lift_selection()
    end

    selection.x = stroke.selection.x + x - stroke.x
    selection.y = stroke.selection.y + y - stroke.y
    place_floating()
  elseif stroke.selection == nil then
    local is_click = x == stroke.x and y == stroke.y

    floating = nil
    selection = is_click and cell_at(x, y) or area_between(stroke.x, stroke.y, x, y)
  end
end

local function continue_stroke(x, y)
  if tool.name == "Pencil" then
    pictures.draw_line(picture, stroke.last_x, stroke.last_y, x, y, stroke.color, brush_size)
  elseif tool.draw then
    continue_shape(x, y)
  elseif tool.name == "Select" then
    continue_selection(x, y)
  end

  stroke.last_x, stroke.last_y = x, y
end

local function use_canvas()
  local mouse_x, mouse_y, buttons = mouse()
  local x, y = uiplus.view.position(view, mouse_x, mouse_y)

  if tool.name ~= "Move" and stroke == nil then
    for _, button in { LEFT_BUTTON, RIGHT_BUTTON } do
      if ui.pressed(view.x, view.y, view.width, view.height, button) then
        start_stroke(x, y, button)
      end
    end
  end

  if stroke == nil then
    return
  elseif bit32.btest(buttons, stroke.button) then
    continue_stroke(x, y)
    update_shown_picture()
    return
  end

  if shown_picture.pixels ~= stroke.old_pixels then
    finish_change()
  end

  stroke = nil
end

local function clip_to_picture()
  local left, top = math.max(view.x - view.scroll_x, view.x), math.max(view.y - view.scroll_y, view.y)
  local right = math.min(view.x - view.scroll_x + picture.width * view.zoom, view.x + view.width)
  local bottom = math.min(view.y - view.scroll_y + picture.height * view.zoom, view.y + view.height)

  clip(left, top, right - left, bottom - top)
end

local function draw_canvas()
  uiplus.view.start_drawing(view)
  clip_to_picture()
  drawspr(checker, 0, 0, 0, 0, 1, 1, 0, 0, true)
  drawspr(shown_picture, 0, 0, 0)
  uiplus.view.finish_drawing()

  if is_grid_shown then
    uiplus.view.draw_grid(view, picture.width, picture.height, grid_width, grid_height, GRID_COLOR)
  end

  if selection then
    local x = view.x - view.scroll_x + selection.x * view.zoom
    local y = view.y - view.scroll_y + selection.y * view.zoom

    clip(view.x, view.y, view.width, view.height)
    rect(x, y, selection.width * view.zoom + 1, selection.height * view.zoom + 1, SELECTION_COLOR)
    clip()
  end
end

local function draw_tools()
  for i, entry in TOOLS do
    local icon = entry.is_filled and entry.filled_icon or entry.icon
    local options = { is_selected = entry == tool, color = BUTTON_COLOR, hint = entry.name }

    if ui.icon_button(icons, icon, TOOLS_LEFT, TOOLS_TOP + (i - 1) * TOOL_STEP, ICON_SIZE, ICON_SIZE, options) then
      select_tool(entry)
    end
  end

  if ui.button(tostring(brush_size), TOOLS_LEFT, BRUSH_TOP, ICON_SIZE, ICON_SIZE, { hint = "Brush size" }) then
    brush_size = BRUSH_SIZES[table.find(BRUSH_SIZES, brush_size) % #BRUSH_SIZES + 1]
  end
end

local function use_swatch(color, x, y, width, height)
  if color == brush_color then
    rect(x - 1, y - 1, width + 2, height + 2, TEXT_COLOR)
  end

  if ui.pressed(x, y, width, height) then
    brush_color = color
  end
end

local function draw_colors()
  for color = 0, TRANSPARENT - 1 do
    local column = color % SWATCHES_PER_ROW
    local x = SWATCHES_LEFT + column * (SWATCH_WIDTH + 1) + column // SHADES * 2
    local y = SWATCHES_TOP + color // SWATCHES_PER_ROW * (SWATCH_HEIGHT + 1)

    fillrect(x, y, SWATCH_WIDTH, SWATCH_HEIGHT, color)
    use_swatch(color, x, y, SWATCH_WIDTH, SWATCH_HEIGHT)
  end

  clip(TOOLS_LEFT, SWATCHES_TOP, ICON_SIZE, TRANSPARENT_HEIGHT)
  drawspr(checker, 0, TOOLS_LEFT, SWATCHES_TOP, 0, SWATCH_CHECKER_SCALE, SWATCH_CHECKER_SCALE, 0, 0, true)
  clip()
  use_swatch(TRANSPARENT, TOOLS_LEFT, SWATCHES_TOP, ICON_SIZE, TRANSPARENT_HEIGHT)
end

local function draw_status()
  local mouse_x, mouse_y = mouse()
  local x, y = uiplus.view.position(view, mouse_x, mouse_y)
  local place = ""

  if ui.is_over(view.x, view.y, view.width, view.height) and pictures.is_inside(picture, x, y) then
    local column, row, columns = x // grid_width, y // grid_height, picture.width // grid_width

    place = "Pixel " .. x .. ", " .. y

    if column < columns then
      place = place .. "  sprite " .. row * columns + column
    end
  end

  ui.status(tool.name, place)
end

function _draw()
  clear(PANEL_COLOR)
  ui.start()

  uiplus.view.use(view, picture.width, picture.height, tool.name == "Move")
  use_canvas()
  draw_canvas()

  fillrect(VIEW_WIDTH, VIEW_TOP, TOOLS_LEFT - VIEW_WIDTH + TOOL_STEP, VIEW_HEIGHT, PANEL_COLOR)
  uiplus.title_bar(path, is_changed, menu_choices())
  uiplus.view.zoom_buttons(view, ZOOM_LEFT, 1)

  if ui.icon_button(icons, SAVE_ICON, TOOLS_LEFT, 0, ICON_SIZE, ICON_SIZE, { color = SAVE_COLOR, hint = "Save" }) then
    save()
  end

  draw_tools()
  draw_colors()
  draw_status()
  ui.finish()
end
