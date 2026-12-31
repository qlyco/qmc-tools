-- What all parts of the program share.
local ui = include("libui")
local undo = include("libundo")
local brush = include("brush.lua")
local camera = include("camera.lua")
local constants = include("constants.lua")
local faces = include("faces.lua")
local objects = include("objects.lua")
local sheet = include("sheet.lua")
local vectors = include("vectors.lua")

local FARTHEST_CELL = 60

local path = args[1] and fullpath(args[1])

---@type any
local editor = {
  scene = {},
  -- The number of the object that is edited, or was selected last.
  current = 1,
  is_editing = false,
  -- The numbers of the selected objects, as keys.
  chosen = {},

  -- The faces of the edited object, and the selected ones.
  all = {},
  selection = {},
  -- The numbers of the selected points, for each face. When faces are selected too, it's only in those.
  corners = {},

  -- The faces of all objects as the camera sees them, and the numbers of their objects.
  visible = {},
  owners = {},
  visible_angle = nil,
  mesh = nil,

  tool = constants.PENCIL,
  tool_before = constants.PENCIL,
  area = brush.new(0, 0, sheet.TILE_SIZE, sheet.TILE_SIZE),
  is_erasing = false,
  is_boxing = false,
  plane = { axis = 2, level = 0 },
  levels = { 0, 0, 0 },

  -- What the selection rotates around. Without it, that's the middle of the selection.
  cursor = nil,

  is_grid_shown = true,
  is_lit = false,

  -- The selected faces and their areas, while the sheet edits them.
  edited = nil,
  -- What the mouse does while its button is held down, or until the next click after a shortcut.
  stroke = nil,

  copied = nil,
  image = nil,
  path = path,
  folder = path and path:match("^(.*)/") or cwd(),
  history = nil,
  is_changed = false,
}

function editor.has_selection()
  return next(editor.selection) ~= nil
end

function editor.has_corners()
  return next(editor.corners) ~= nil
end

function editor.clear_selection()
  editor.selection, editor.corners = {}, {}
end

function editor.update_mesh()
  editor.visible, editor.owners, editor.visible_angle = {}, {}, camera.angle

  for i, object in editor.scene do
    local list = editor.is_editing and i == editor.current and editor.all or objects.seen_faces(object, camera.angle)

    for _, face in list do
      table.insert(editor.visible, face)
      editor.owners[face] = i
    end
  end

  ---@type any
  local image = editor.image
  editor.mesh = #editor.visible > 0 and faces.to_mesh(editor.visible, image.texture) or nil
end

function editor.has_billboard()
  for _, object in editor.scene do
    if object.is_billboard then return true end
  end

  return false
end

function editor.finish_change()
  if editor.is_editing then
    editor.scene[editor.current] = objects.with_faces(editor.scene[editor.current], editor.all)
  end

  undo.add(editor.history, { scene = table.clone(editor.scene), current = editor.current })
  editor.is_changed = true
  editor.update_mesh()
end

local function remove_empty_objects()
  for i = #editor.scene, 1, -1 do
    if #editor.scene[i].faces == 0 then table.remove(editor.scene, i) end
  end
end

function editor.change_history(direction)
  local state = direction(editor.history)

  editor.scene, editor.current = table.clone(state.scene), state.current
  editor.is_editing = editor.is_editing and editor.scene[editor.current] ~= nil
  if not editor.is_editing then remove_empty_objects() end

  editor.all = editor.is_editing and editor.scene[editor.current].faces or {}
  editor.chosen = {}
  editor.clear_selection()
  editor.update_mesh()
  editor.is_changed = true
end

-- The plane goes through the point under the mouse.
function editor.choose_plane(axis, point)
  editor.levels[axis] = vectors.round_to(point and point[axis] or editor.levels[axis], constants.PIXEL)
  editor.plane = { axis = axis, level = editor.levels[axis] }
end

function editor.is_mouse_in_view()
  return ui.is_over(0, constants.VIEW_TOP, constants.VIEW_WIDTH, constants.VIEW_HEIGHT) and not ui.is_popup_open()
end

function editor.plane_point(x, y, on_plane)
  local ray = camera.ray(x, y)
  local distance = (on_plane.level - camera.position[on_plane.axis]) / ray[on_plane.axis]

  if distance <= 0 or distance > FARTHEST_CELL then return nil end

  return vectors.add(camera.position, ray, distance)
end

function editor.point_under_mouse()
  local x, y = mouse()
  if not editor.is_mouse_in_view() then return nil end

  local _, point = camera.find_face(editor.visible, x, y)

  return point or editor.plane_point(x, y, editor.plane)
end

function editor.select_tool(new_tool)
  if new_tool == constants.PICKER and editor.tool ~= constants.PICKER then editor.tool_before = editor.tool end

  if constants.DRAWING_TOOLS[new_tool] then editor.clear_selection() else editor.is_erasing = false end

  editor.tool = new_tool
  editor.is_boxing = false
end

function editor.start_editing()
  if not editor.chosen[editor.current] then
    ui.toast("Select an object")
    return
  end

  editor.is_editing, editor.is_boxing = true, false
  editor.all = editor.scene[editor.current].faces
  editor.clear_selection()
  editor.update_mesh()
end

-- Tiles without an area and objects without tiles go away.
local function stop_editing()
  editor.scene[editor.current] = objects.with_faces(editor.scene[editor.current], faces.without_flat(editor.all))
  editor.is_editing, editor.is_boxing = false, false
  editor.chosen = { [editor.current] = true }

  if #editor.scene[editor.current].faces == 0 then
    remove_empty_objects()
    editor.chosen = {}
  end

  editor.update_mesh()
end

function editor.change_mode()
  if editor.is_editing then stop_editing() else editor.start_editing() end
end

function editor.chosen_numbers()
  local numbers = {}

  for i in editor.scene do
    if editor.chosen[i] then table.insert(numbers, i) end
  end

  return numbers
end

function editor.is_anything_selected()
  if editor.is_editing then return editor.has_selection() or editor.has_corners() end

  return next(editor.chosen) ~= nil
end

function editor.has_selected_tiles()
  return editor.is_editing and editor.has_selection() or not editor.is_editing and editor.is_anything_selected()
end

function editor.without(list, removed)
  local result = {}

  for _, face in list do
    if not removed[face] then table.insert(result, face) end
  end

  return result
end

function editor.snapshot()
  return {
    scene = table.clone(editor.scene), current = editor.current, chosen = editor.chosen,
    all = editor.all, selection = editor.selection, corners = editor.corners,
  }
end

function editor.restore(old)
  editor.scene, editor.current, editor.chosen = old.scene, old.current, old.chosen
  editor.all, editor.selection, editor.corners = old.all, old.selection, old.corners
  editor.update_mesh()
end

return editor
