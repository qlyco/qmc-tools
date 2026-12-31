-- The title bar, the buttons, the spritesheet and the status bar.
local ui = include("libui")
local uiplus = include("libuiplus")
local undo = include("libundo")
local actions = include("actions.lua")
local brush = include("brush.lua")
local commands = include("commands.lua")
local constants = include("constants.lua")
local editor = include("editor.lua")
local faces = include("faces.lua")
local model = include("model.lua")
local selecting = include("selecting.lua")
local sheet = include("sheet.lua")

local BUTTON_COLOR = 1
local SAVE_COLOR = 17
local ICON_SIZE = 18
local ICONS_LEFT = 282
local ICONS_PER_ROW = 2
local FIRST_ROW_TOP = 20
local GROUP_GAP = 4
local SAVE_LEFT = 300
local MODE_LEFT = 194
local MODE_WIDTH = 104

local SAVE_ICON, SQUARE_ICON, TRIANGLE_ICON, CURSOR_ICON = 15, 25, 26, 27
local PLANE_NAMES = { "Side", "Floor", "Front" }

local icons = loadspr(appdir() .. "/icons.png", 16, 16)
local next_top = 0

local panels = {}

local function change_grid()
  editor.is_grid_shown = not editor.is_grid_shown
end

local function change_light()
  editor.is_lit = not editor.is_lit
end

local function menu_choices()
  local choices = {
    { "Undo", undo.has_back(editor.history) and function() editor.change_history(undo.back) end, "Ctrl Z" },
    { "Redo", undo.has_forward(editor.history) and function() editor.change_history(undo.forward) end, "Ctrl Y" },
    { "Copy", editor.has_selected_tiles() and actions.copy, "Ctrl C" },
    { "Paste", editor.copied and actions.paste, "Ctrl V" },
    { "Select all", #(editor.is_editing and editor.all or editor.scene) > 0 and actions.select_all, "A" },
  }

  if editor.is_editing then
    table.insert(choices, { "New object from tiles", editor.has_selection() and actions.separate, "P" })
    table.insert(choices, { "Show both sides", editor.has_selection() and actions.add_other_sides })
  else
    table.insert(choices, { "Rename", editor.chosen[editor.current] and actions.rename })
  end

  for _, choice in {
    {},
    { "Image", model.choose_image, editor.image.path and editor.image.path:match("[^/]*$") or "Palette" },
    { editor.is_lit and "Light off" or "Light on", change_light, "Z" },
    { editor.is_grid_shown and "Hide grid" or "Show grid", change_grid },
    {},
    { "Save as", function() uiplus.save_box(editor.path, ".obj", model.store_model) end },
    { "Leave", model.leave, "Esc" },
  } do
    table.insert(choices, choice)
  end

  return choices
end

local function icon_button(choice, number, is_selected)
  local x = ICONS_LEFT + number % ICONS_PER_ROW * (ICON_SIZE + 1)
  local y = next_top + number // ICONS_PER_ROW * (ICON_SIZE + 2)
  local options = { is_selected = is_selected, color = BUTTON_COLOR, hint = choice[1] .. "  " .. choice[2] }

  return ui.icon_button(icons, choice[3], x, y, ICON_SIZE, ICON_SIZE, options)
end

local function finish_group(count)
  next_top += math.ceil(count / ICONS_PER_ROW) * (ICON_SIZE + 2) + GROUP_GAP
end

local function draw_icons()
  next_top = FIRST_ROW_TOP

  if editor.is_editing then
    for i, choice in commands.TOOLS do
      if icon_button(choice, i - 1, choice[1] == editor.tool) then editor.select_tool(choice[1]) end
    end

    if icon_button({ "Eraser", "X", 9 }, #commands.TOOLS, editor.is_erasing) then actions.change_eraser() end

    finish_group(#commands.TOOLS + 1)
  end

  local mode_actions = editor.is_editing and commands.EDIT_ACTIONS or commands.OBJECT_ACTIONS

  for i, choice in mode_actions do
    local is_selected = editor.is_editing and choice[4] == actions.flip and editor.area.is_flipped
    if icon_button(choice, i - 1, is_selected) then choice[4]() end
  end

  if not editor.is_editing then
    local is_selected = editor.is_anything_selected() and actions.is_billboard()
    if icon_button({ "Billboard", "", 7 }, #mode_actions, is_selected) then actions.change_billboard() end
  end

  finish_group(#mode_actions)

  for i, choice in commands.PLANES do
    if icon_button(choice, i - 1, choice[4] == editor.plane.axis) then editor.choose_plane(choice[4]) end
  end

  if icon_button({ "Cursor", "Shift S", CURSOR_ICON }, #commands.PLANES + 1, editor.cursor ~= nil) then
    actions.change_cursor()
  end

  if editor.is_editing then
    local quad, triangle = { "Quad", "Ctrl T", SQUARE_ICON }, { "Triangle", "Ctrl T", TRIANGLE_ICON }
    local shape = brush.is_triangle(editor.area) and triangle or quad
    if icon_button(shape, #commands.PLANES) then actions.change_shape() end
  end
end

-- With Select, the sheet is an editor for the areas of the selected faces.
local function find_edited()
  if not editor.is_editing or editor.tool ~= constants.SELECT or not editor.has_selection() then return nil end
  if editor.edited and editor.edited.selection == editor.selection then return editor.edited end

  local list = selecting.to_list(editor.all, editor.selection)
  local result = { faces = list, selection = editor.selection, areas = {}, chosen = {} }

  for i, face in result.faces do result.areas[i] = brush.from_uvs(editor.image, face.uvs) end

  return result
end

local function change_areas(areas)
  local new_faces = {}

  for i, face in editor.edited.faces do
    new_faces[i] = faces.new(face.points, brush.uvs(areas[i], editor.image, #face.points))
  end

  editor.all = selecting.replace(editor.all, editor.edited.faces, new_faces)
  editor.selection, editor.corners = selecting.from_list(new_faces), {}
  editor.edited.faces, editor.edited.selection, editor.edited.areas = new_faces, editor.selection, areas
  editor.edited.is_changed = true
  editor.update_mesh()
end

local function edit_areas()
  local areas, chosen_areas = sheet.edit(editor.image, editor.edited.areas, editor.edited.chosen)

  if areas ~= editor.edited.areas then change_areas(areas) end

  editor.edited.chosen = chosen_areas

  if editor.edited.is_changed and not sheet.is_held() then
    editor.edited.is_changed = false
    editor.finish_change()
  end
end

local function use_sheet()
  sheet.scroll(editor.image)
  editor.edited = find_edited()

  if editor.edited then
    edit_areas()
    sheet.draw(editor.image, editor.edited.areas, editor.edited.chosen)
  elseif editor.is_editing then
    local new_area = sheet.choose(editor.image, editor.area)

    if new_area ~= editor.area then editor.is_erasing = false end
    editor.area = new_area
    sheet.draw(editor.image, { editor.area }, { true })
  else
    sheet.draw(editor.image, {}, {})
  end
end

local function pixel_text(units)
  return string.format("%g", math.round(units / constants.PIXEL * 100) / 100 + 0)
end

function panels.status_text()
  local stroke = editor.stroke
  local object = editor.chosen[editor.current] and editor.scene[editor.current]
  local name = editor.is_editing and editor.tool or object and object.name or "No object"

  if editor.is_boxing or stroke and stroke.kind == constants.BOX then return constants.BOX end
  if stroke and stroke.kind ~= constants.DRAW then name = stroke.kind end
  if stroke and stroke.axis then name = name .. " " .. constants.AXIS_NAMES[stroke.axis] end

  if stroke and stroke.movement then
    local x, y, z = table.unpack(stroke.movement)
    return string.format("%s  %s %s %s px", name, pixel_text(x), pixel_text(y), pixel_text(z))
  elseif stroke and stroke.degrees then
    return string.format("%s  %g degrees", name, stroke.degrees)
  elseif stroke and stroke.pixels then
    return name .. "  " .. stroke.pixels .. " px"
  elseif sheet.is_dragging() and editor.edited == nil then
    local left, top, right, bottom = brush.range(editor.area)
    return string.format("%dx%d px", right - left, bottom - top)
  end

  return name .. "  " .. PLANE_NAMES[editor.plane.axis] .. " " .. editor.plane.level / constants.PIXEL .. " px"
end

function panels.draw(is_busy)
  local save_options = { color = SAVE_COLOR, hint = "Save  Ctrl S" }
  local mode = editor.is_editing and "Edit mode" or "Object mode"
  local mode_options = { color = BUTTON_COLOR, hint = "Change mode  Tab" }

  uiplus.title_bar(editor.path, editor.is_changed, is_busy and {} or menu_choices())

  if ui.button(mode, MODE_LEFT, 0, MODE_WIDTH, ICON_SIZE, mode_options) then editor.change_mode() end

  if ui.icon_button(icons, SAVE_ICON, SAVE_LEFT, 0, ICON_SIZE, ICON_SIZE, save_options) then model.save() end

  draw_icons()
  use_sheet()
end

return panels
