-- What the buttons and shortcuts do with the selection.
local ui = include("libui")
local brush = include("brush.lua")
local camera = include("camera.lua")
local constants = include("constants.lua")
local editor = include("editor.lua")
local faces = include("faces.lua")
local moving = include("moving.lua")
local objects = include("objects.lua")
local rotating = include("rotating.lua")
local selecting = include("selecting.lua")
local vectors = include("vectors.lua")

local actions = {}

function actions.add_object()
  table.insert(editor.scene, objects.new(objects.free_name(editor.scene, "object"), {}))
  editor.current = #editor.scene
  editor.chosen = { [editor.current] = true }
  editor.start_editing()
  editor.select_tool(constants.PENCIL)
  editor.finish_change()
end

function actions.select_all()
  if editor.is_editing then
    editor.select_tool(constants.SELECT)
    editor.selection, editor.corners = selecting.from_list(editor.all), {}
    return
  end

  for i in editor.scene do editor.chosen[i] = true end
end

-- change gets a list of faces, and returns the new ones in the same order.
local function change_selected(change)
  if editor.is_editing then
    local list = selecting.to_list(editor.all, editor.selection)
    local new_list = change(list)

    editor.all = selecting.replace(editor.all, list, new_list)
    editor.selection, editor.corners = selecting.from_list(new_list), {}
    editor.finish_change()
    return
  end

  local list, counts = {}, {}

  for _, i in editor.chosen_numbers() do
    table.move(editor.scene[i].faces, 1, #editor.scene[i].faces, #list + 1, list)
    counts[i] = #list
  end

  local new_list, first = change(list), 1

  for _, i in editor.chosen_numbers() do
    editor.scene[i] = objects.with_faces(editor.scene[i], table.move(new_list, first, counts[i], 1, {}))
    first = counts[i] + 1
  end

  editor.finish_change()
end

local function has_corners(face, count)
  local numbers, found = editor.corners[face] or {}, 0

  for _ in numbers do found += 1 end

  return found >= count
end

-- With only points, it's the tiles that use an edge. Without an edge, it's the ones that use the point.
local function delete_faces()
  local removed = {}

  for count = 2, 1, -1 do
    for _, face in editor.all do
      if has_corners(face, count) then removed[face] = true end
    end

    if next(removed) then break end
  end

  editor.all = editor.without(editor.all, editor.has_selection() and editor.selection or removed)
  editor.clear_selection()
end

function actions.delete()
  if editor.is_editing then
    delete_faces()
  else
    local numbers = editor.chosen_numbers()

    for i = #numbers, 1, -1 do table.remove(editor.scene, numbers[i]) end

    editor.chosen, editor.current = {}, 0
  end

  editor.finish_change()
end

function actions.change_eraser()
  if not constants.DRAWING_TOOLS[editor.tool] then editor.select_tool(constants.PENCIL) end

  editor.is_erasing = not editor.is_erasing
end

function actions.erase()
  if editor.is_anything_selected() then
    actions.delete()
  elseif editor.is_editing then
    actions.change_eraser()
  end
end

function actions.copy()
  editor.copied = {}

  if editor.is_editing then
    editor.copied[1] = objects.new(editor.scene[editor.current].name, selecting.to_list(editor.all, editor.selection))
    return
  end

  for _, i in editor.chosen_numbers() do table.insert(editor.copied, editor.scene[i]) end
end

-- Puts the middle of the bottom of the copied tiles on a point.
function actions.paste()
  local everything, list = {}, {}

  for _, object in editor.copied do table.move(object.faces, 1, #object.faces, #everything + 1, everything) end

  local low, high = faces.range(everything)
  local middle = { (low[1] + high[1]) / 2, low[2], (low[3] + high[3]) / 2 }
  local movement = vectors.add(editor.point_under_mouse() or camera.target, middle, -1)

  for axis = 1, 3 do movement[axis] = vectors.round_to(movement[axis], constants.PIXEL) end

  editor.chosen = {}

  for _, object in editor.copied do
    local moved = selecting.moved(object.faces, movement)

    table.move(moved, 1, #moved, #list + 1, list)

    if not editor.is_editing then
      local name = objects.free_name(editor.scene, object.name)

      table.insert(editor.scene, objects.new(name, moved, object.is_billboard))
      editor.current = #editor.scene
      editor.chosen[editor.current] = true
    end
  end

  if editor.is_editing then
    editor.select_tool(constants.SELECT)
    editor.all, editor.selection, editor.corners = table.clone(editor.all), selecting.from_list(list), {}
    for _, face in list do faces.put(editor.all, face) end
  end

  editor.finish_change()
end

function actions.add_other_sides()
  editor.all = table.clone(editor.all)

  for _, face in selecting.to_list(editor.all, editor.selection) do faces.put(editor.all, faces.reversed(face)) end

  editor.finish_change()
end

function actions.separate()
  local list = selecting.to_list(editor.all, editor.selection)

  table.insert(editor.scene, objects.new(objects.free_name(editor.scene, editor.scene[editor.current].name), list))
  editor.all = editor.without(editor.all, editor.selection)
  editor.clear_selection()
  editor.finish_change()
end

function actions.join()
  local numbers, list = editor.chosen_numbers(), {}
  if #numbers < 2 then return end

  for _, i in numbers do table.move(editor.scene[i].faces, 1, #editor.scene[i].faces, #list + 1, list) end
  for i = #numbers, 2, -1 do table.remove(editor.scene, numbers[i]) end

  editor.current = numbers[1]
  editor.chosen = { [editor.current] = true }
  editor.scene[editor.current] = objects.with_faces(editor.scene[editor.current], list)
  editor.finish_change()
end

function actions.is_billboard()
  return editor.scene[editor.current] ~= nil and editor.scene[editor.current].is_billboard or false
end

function actions.change_billboard()
  local new_value = not actions.is_billboard()

  for _, i in editor.chosen_numbers() do
    editor.scene[i] = objects.new(editor.scene[i].name, editor.scene[i].faces, new_value)
  end

  editor.finish_change()
end

function actions.rename()
  ui.text_box("Name", editor.scene[editor.current].name, function(name)
    name = name:gsub("%s+", "_")
    if name == "" or editor.scene[editor.current] == nil or name == editor.scene[editor.current].name then return end

    local object = editor.scene[editor.current]
    editor.scene[editor.current] = objects.new(objects.free_name(editor.scene, name), object.faces, object.is_billboard)
    editor.finish_change()
  end)
end

function actions.change_fold()
  local x, y = mouse()
  local face = editor.is_editing and editor.is_mouse_in_view() and camera.find_face(editor.all, x, y)
  if not face then return end

  editor.all = table.clone(editor.all)
  faces.put(editor.all, faces.with_other_fold(face))
  editor.clear_selection()
  editor.finish_change()
end

-- With a drawing tool, it's a quarter turn for the next tile.
function actions.rotate()
  if editor.is_editing and editor.tool ~= constants.SELECT then
    editor.area.turns = (editor.area.turns + 1) % 4
    return
  end

  if not editor.is_anything_selected() then moving.select_under_mouse(false) end
  if editor.is_anything_selected() then rotating.start(nil) end
end

-- With a drawing tool, it flips the next tile.
function actions.flip()
  if editor.has_selected_tiles() then
    local choices = {}

    for axis, name in constants.AXIS_NAMES do
      table.insert(choices, { name, function()
        change_selected(function(list) return selecting.flipped(list, axis, editor.cursor) end)
      end })
    end

    ui.message_box("Flip", choices)
  elseif editor.is_editing then
    editor.area.is_flipped = not editor.area.is_flipped
  end
end

function actions.set_cursor()
  if editor.is_anything_selected() then editor.cursor = moving.selected_middle() end
end

function actions.remove_cursor()
  editor.cursor = nil
end

function actions.change_cursor()
  if editor.cursor then actions.remove_cursor() else actions.set_cursor() end
end

function actions.change_shape()
  local left, top, right, bottom = brush.range(editor.area)

  editor.area = brush.new(left, top, right - left, bottom - top, not brush.is_triangle(editor.area))
end

function actions.move()
  if editor.is_editing then editor.select_tool(constants.SELECT) end
  if not editor.is_anything_selected() then moving.select_under_mouse(false) end
  if editor.is_anything_selected() then moving.start_moving(nil) end
end

function actions.duplicate()
  if editor.is_editing then editor.select_tool(constants.SELECT) end
  if not editor.is_anything_selected() then moving.select_under_mouse(true) end
  if not editor.has_selected_tiles() then return end

  local old = editor.snapshot()

  if editor.is_editing then
    local list = selecting.moved(selecting.to_list(editor.all, editor.selection), { 0, 0, 0 })

    editor.all = table.move(list, 1, #list, #editor.all + 1, table.clone(editor.all))
    editor.selection, editor.corners = selecting.from_list(list), {}
  else
    local numbers = editor.chosen_numbers()
    editor.chosen = {}

    for _, i in numbers do
      local object = editor.scene[i]
      local name = objects.free_name(editor.scene, object.name)

      table.insert(editor.scene, objects.new(name, object.faces, object.is_billboard))
      editor.current = #editor.scene
      editor.chosen[editor.current] = true
    end
  end

  moving.start_moving(nil, old)
end

return actions