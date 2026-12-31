local ui = include("libui")
local undo = include("libundo")
local pointer = include("libui/pointer.lua")
local actions = include("actions.lua")
local camera = include("camera.lua")
local commands = include("commands.lua")
local constants = include("constants.lua")
local display = include("display.lua")
local editor = include("editor.lua")
local model = include("model.lua")
local moving = include("moving.lua")
local objects = include("objects.lua")
local panels = include("panels.lua")
local strokes = include("strokes.lua")

function _init()
  local image_path = editor.path and fstat(editor.path) == "file" and model.open_model() or nil

  model.use_palette()
  if args[2] then image_path = fullpath(args[2]) end
  if image_path then model.load_image(image_path) end

  local is_new = #editor.scene == 0

  if is_new then editor.scene = { objects.new("object", {}) } end
  if #editor.scene == 1 then editor.chosen = { true } end

  editor.history = undo.new({ scene = table.clone(editor.scene), current = editor.current })
  editor.update_mesh()

  if is_new then editor.start_editing() end
end

local function move_plane(pixels)
  editor.levels[editor.plane.axis] += pixels * constants.PIXEL
  editor.choose_plane(editor.plane.axis)
end

-- Ctrl C
function _break()
  if editor.has_selected_tiles() and editor.stroke == nil and not ui.is_popup_open() then actions.copy() end
end

local function is_pressed(shortcut)
  local words = shortcut:lower():split(" ")

  return keyp(words[#words]) and key("ctrl") == (words[1] == "ctrl") and key("shift") == (words[1] == "shift")
end

-- Until the end of the movement. The same key again unlocks it. New tiles stay on their plane.
local function lock_axis()
  local stroke = editor.stroke

  for axis, name in constants.AXIS_NAMES do
    if is_pressed(name) and axis ~= stroke.fixed_axis then
      stroke.axis = stroke.axis ~= axis and axis or nil
      stroke.last_x = nil
    end
  end
end

local function use_edit_keys()
  for _, choice in commands.TOOLS do
    if is_pressed(choice[2]) then editor.select_tool(choice[1]) end
  end

  if is_pressed("Ctrl T") then actions.change_shape() end
  if is_pressed("J") then actions.change_fold() end
  if is_pressed("X") then actions.erase() end
end

function _update()
  camera.use_mouse(editor.is_mouse_in_view(), editor.stroke ~= nil)

  if editor.stroke and editor.stroke.start then lock_axis() end
  if ui.is_popup_open() or editor.stroke then return end

  if is_pressed("Tab") then
    editor.change_mode()
    return
  end

  if editor.is_editing then use_edit_keys() end

  for _, choice in editor.is_editing and commands.EDIT_ACTIONS or commands.OBJECT_ACTIONS do
    if is_pressed(choice[2]) then
      choice[4]()
      return
    end
  end

  for _, choice in commands.PLANES do
    if is_pressed(choice[2]) then editor.choose_plane(choice[4], editor.point_under_mouse()) end
  end

  if is_pressed("Shift S") then actions.set_cursor() end
  if is_pressed("Shift C") then actions.remove_cursor() end
  if is_pressed("B") then moving.start_box() end
  if is_pressed("Ctrl S") then model.save() end
  if keyp("up", true) then move_plane(1) end
  if keyp("down", true) then move_plane(-1) end
  if (keyp("delete") or keyp("backspace")) and editor.is_anything_selected() then actions.delete() end
end

function _draw()
  local is_busy = editor.stroke ~= nil

  clear(constants.PANEL_COLOR)
  ui.start()

  -- The click that ends a movement can't press a button.
  pointer.is_blocked = is_busy or ui.is_popup_open()

  camera.use()
  strokes.use_view()
  display.draw_view()
  panels.draw(is_busy)
  ui.status(panels.status_text(), (editor.mesh and editor.mesh.count or 0) .. " triangles")
  ui.finish()
end
