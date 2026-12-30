local ui = include("libui")
local uiplus = include("libuiplus")
local undo = include("libundo")
local brush = include("brush.lua")
local building = include("building.lua")
local camera = include("camera.lua")
local cutting = include("cutting.lua")
local faces = include("faces.lua")
local files = include("files.lua")
local selecting = include("selecting.lua")
local shaping = include("shaping.lua")
local sheet = include("sheet.lua")
local swatches = include("swatches.lua")
local vectors = include("vectors.lua")

-- The size of a pixel of the image in the model. Everything moves in this step.
local PIXEL = 1 / brush.PIXELS_PER_UNIT

local VIEW_TOP = 18
local VIEW_WIDTH = 280
local VIEW_HEIGHT = 160
local ICON_SIZE = 18
local ICONS_LEFT = 282
local ICONS_PER_ROW = 2
local TOOLS_TOP = 20
local PLANES_TOP = 142
local TURN_TOP = 184
local SAVE_LEFT = 300

local PANEL_COLOR = 0
local BUTTON_COLOR = 1
local CURSOR_COLOR = 14
local SAVE_COLOR = 17
local BACKGROUND_COLOR = 24
local MIDDLE_COLOR = 26
local PIVOT_COLOR = 3
local CHOSEN_COLOR = 3

local PALETTE_NAME = "palette.png"
local GRID_LINES = 8
local SMALLEST_CELL = 8
local FARTHEST_CELL = 60
local SMALLEST_DRAG = 3

local PENCIL, SQUARE, PAINT, PICKER, SHAPE = "Pencil", "Square", "Paint", "Picker", "Shape"
local PULL, BLOCK, BILLBOARD, SELECT = "Pull", "Block", "Billboard", "Select"
local INSET, CUT = "Inset", "Cut"

-- The name, the key and the icon.
local TOOLS = {
  { PENCIL, "q", 0 }, { SQUARE, "w", 1 }, { PAINT, "e", 2 }, { PICKER, "r", 3 }, { SHAPE, "a", 4 },
  { PULL, "s", 5 }, { INSET, "i", 17 }, { CUT, "k", 18 }, { BLOCK, "d", 6 }, { BILLBOARD, "f", 7 },
  { SELECT, "t", 8 },
}

-- The number is the axis that the plane is on.
local PLANES = { { "Floor", "1", 2 }, { "Front", "2", 3 }, { "Side", "3", 1 } }
local PLANE_NAMES = { "Side", "Floor", "Front" }
local AXIS_NAMES = { "X", "Y", "Z" }
local AXIS_LENGTH = 50
local ERASER_ICON, FIRST_PLANE_ICON, TURN_ICON, FLIP_ICON, SAVE_ICON = 9, 10, 13, 14, 15
local TRIANGLE_ICON = 16

local icons = loadspr(appdir() .. "/icons.png", 16, 16)
---@type any
local path = args[1] and fullpath(args[1])
local folder = path and path:match("^(.*)/") or cwd()
---@type any
local image = nil

---@type any[]
local all = {}
-- The faces as the camera sees them. Billboards are turned to it.
---@type any[]
local shown = {}
local shown_angle = nil
---@type any
local mesh = nil
---@type any
local selection = {}
---@type any
local copied = nil

local tool, tool_before = PENCIL, PENCIL
---@type any
local area = brush.new(0, 0, sheet.TILE_SIZE, sheet.TILE_SIZE)
local is_erasing = false
local plane = { axis = 2, level = 0 }
local levels = { 0, 0, 0 }
local is_grid_shown = true
local is_lit = false

-- The selected faces and their areas, while the sheet edits them.
---@type any
local edited = nil

-- What the mouse does while the button is held down.
---@type any
local stroke = nil
---@type any
local history = nil
local is_changed = false

local function update_mesh()
  shown, shown_angle = {}, camera.angle

  for i, face in all do shown[i] = face.pivot and faces.turned(face, camera.angle) or face end

  mesh = #all > 0 and faces.to_mesh(shown, image.texture) or nil
end

local function has_billboard()
  for _, face in all do
    if face.pivot then return true end
  end

  return false
end

local function finish_change()
  undo.add(history, table.clone(all))
  is_changed = true
end

local function change_history(direction)
  all = table.clone(direction(history))
  selection = {}
  update_mesh()
  is_changed = true
end

-- The plane goes through the point under the mouse.
local function choose_plane(axis, point)
  levels[axis] = vectors.round_to(point and point[axis] or levels[axis], PIXEL)
  plane = { axis = axis, level = levels[axis] }
end

local function use_texture(texture, texture_path)
  image = { path = texture_path, texture = texture, width = texture.width, height = texture.height }
  area = sheet.tile_at(image, 0, 0, brush.is_triangle(area))
  update_mesh()
end

local function load_image(new_path)
  local is_ok, texture = pcall(loadspr, new_path)

  if not is_ok then
    ui.toast((tostring(texture):gsub("^.*/", "")))
    return
  end

  loadpalette(new_path)
  use_texture(texture, new_path)
end

-- The colors of qmc as an image. It gets its file when the model is saved.
local function use_palette()
  local palette_path = folder .. "/" .. PALETTE_NAME

  if fstat(palette_path) then
    load_image(palette_path)
  else
    palette()
    use_texture(swatches.create(), nil)
  end
end

local function find_images()
  local names = {}

  for _, name in fstat(folder .. "/") == "folder" and ls(folder .. "/") or {} do
    if name:lower():match("%.png$") and name ~= PALETTE_NAME then table.insert(names, name) end
  end

  return names
end

local function store_model(new_path)
  if image.path == nil then
    image.path = (new_path:match("^.*/") or "") .. PALETTE_NAME
    if not fstat(image.path) then storespr(image.path, image.texture) end
  end

  files.store(new_path, all, image.path)
  path = new_path
  is_changed = false
end

local function save(on_saved)
  uiplus.save(path, ".obj", store_model, on_saved)
end

local function leave()
  if is_changed then uiplus.leave_box(save) else exit() end
end

local function choose_image()
  local choices = { { "Palette", use_palette } }

  for _, name in find_images() do
    table.insert(choices, { name, function() load_image(folder .. "/" .. name) end })
  end

  ui.menu(choices, 0, VIEW_TOP)
end

local function is_mouse_in_view()
  return ui.is_over(0, VIEW_TOP, VIEW_WIDTH, VIEW_HEIGHT) and not ui.is_popup_open()
end

local function plane_point(x, y, on_plane)
  local ray = camera.ray(x, y)
  local distance = (on_plane.level - camera.position[on_plane.axis]) / ray[on_plane.axis]

  if distance <= 0 or distance > FARTHEST_CELL then return nil end

  return vectors.add(camera.position, ray, distance)
end

local function point_under_mouse()
  local x, y = mouse()
  if not is_mouse_in_view() then return nil end

  local _, point = camera.find_face(shown, x, y)

  return point or plane_point(x, y, plane)
end

local function has_selection()
  return next(selection) ~= nil
end

local function select_all()
  selection = selecting.from_list(all)
  tool = SELECT
end

local function copy()
  copied = selecting.to_list(all, selection)
end

local function paste()
  selection = selecting.paste(all, copied, point_under_mouse() or camera.target, PIXEL)
  tool = SELECT
  update_mesh()
  finish_change()
end

local function delete()
  all = table.clone(all)

  for i = #all, 1, -1 do
    if selection[all[i]] then table.remove(all, i) end
  end

  selection = {}
  update_mesh()
  finish_change()
end

local function change_selection(change)
  all, selection = change(all, selection, plane.axis, PIXEL)
  update_mesh()
  finish_change()
end

local function add_other_sides()
  for _, face in selecting.to_list(all, selection) do
    if not face.pivot then faces.put(all, faces.reversed(face)) end
  end

  update_mesh()
  finish_change()
end

local function change_fold()
  local x, y = mouse()
  local face = is_mouse_in_view() and camera.find_face(shown, x, y)

  if face and not face.pivot then
    faces.put(all, faces.with_other_fold(face))
    update_mesh()
    finish_change()
  end
end

local function turn()
  if tool == SHAPE then
    change_fold()
  elseif tool == SELECT and has_selection() then
    change_selection(selecting.turn)
  else
    area.turns = (area.turns + 1) % 4
  end
end

local function flip()
  if tool == SELECT and has_selection() then
    change_selection(selecting.flip)
  else
    area.is_flipped = not area.is_flipped
  end
end

local function change_shape()
  local left, top, right, bottom = brush.range(area)

  area = brush.new(left, top, right - left, bottom - top, not brush.is_triangle(area))
end

local function menu_choices()
  return {
    { "Undo", undo.has_back(history) and function() change_history(undo.back) end, "Ctrl Z" },
    { "Redo", undo.has_forward(history) and function() change_history(undo.forward) end, "Ctrl Y" },
    { "Copy", has_selection() and copy, "Ctrl C" },
    { "Paste", copied and paste, "Ctrl V" },
    { "Select all", #all > 0 and select_all, "Ctrl A" },
    { "Delete", has_selection() and delete, "Delete" },
    { "Show both sides", has_selection() and add_other_sides, "B" },
    {},
    { "Image", choose_image, image.path and image.path:match("[^/]*$") or "Palette" },
    { is_lit and "Light off" or "Light on", function() is_lit = not is_lit end, "L" },
    { is_grid_shown and "Hide grid" or "Show grid", function() is_grid_shown = not is_grid_shown end, "G" },
    {},
    { "Save as", function() uiplus.save_box(path, ".obj", store_model) end },
    { "Leave", leave, "Esc" },
  }
end

local function open_model()
  local image_path

  all, image_path = files.load(path)

  if not files.is_own(path) then
    path = nil
    ui.toast("Opened as a copy")
  end

  return image_path
end

function _init()
  local image_path = path and fstat(path) == "file" and open_model() or nil

  use_palette()
  if args[2] then image_path = fullpath(args[2]) end
  if image_path then load_image(image_path) end

  history = undo.new(table.clone(all))
end

local function move_plane(pixels)
  levels[plane.axis] += pixels * PIXEL
  choose_plane(plane.axis)
end

local function select_tool(new_tool)
  if new_tool == PICKER and tool ~= PICKER then tool_before = tool end

  tool = new_tool
end

-- Ctrl C
function _break()
  if has_selection() and not ui.is_popup_open() then copy() end
end

-- Until the mouse button is released. The same key again unlocks it. New tiles stay on their plane.
local function lock_axis()
  for axis, name in AXIS_NAMES do
    if keyp(name:lower()) and axis ~= stroke.fixed_axis then
      stroke.axis = stroke.axis ~= axis and axis or nil
      stroke.last_x = nil
    end
  end
end

function _update()
  camera.use_mouse(is_mouse_in_view())

  if stroke and stroke.start then lock_axis() end
  if ui.is_popup_open() or stroke then return end

  if key("ctrl") then
    if keyp("s") then save() end
    return
  end

  for _, choice in TOOLS do
    if keyp(choice[2]) then select_tool(choice[1]) end
  end

  for _, choice in PLANES do
    if keyp(choice[2]) then choose_plane(choice[3], point_under_mouse()) end
  end

  if keyp("up", true) then move_plane(1) end
  if keyp("down", true) then move_plane(-1) end
  if keyp("z") then turn() end
  if keyp("c") then flip() end
  if keyp("v") then change_shape() end
  if keyp("x") then is_erasing = not is_erasing end
  if keyp("backspace") and has_selection() then delete() end
end

local function camera_side(on_plane)
  return camera.position[on_plane.axis] > on_plane.level and 1 or -1
end

-- Where a block goes: on the face under the mouse, or on the plane.
local function block_plane(x, y)
  local face = camera.find_face(shown, x, y)

  if face then
    local face_plane, side = faces.find_plane(face)
    if face_plane then return face_plane, side end
  end

  return plane, camera_side(plane)
end

-- Tiles line up with others of the same size.
local function step_size(on_plane)
  if tool == BLOCK then return building.block_size(on_plane, area) end

  return brush.size(area)
end

local function find_corner(on_plane, side, point)
  local width, height = step_size(on_plane)
  local right, up = faces.find_position(on_plane, side, point)

  return right // width * width, up // height * height
end

local function new_tile(side, left, bottom)
  local points, uvs = brush.cut_out(area, image)

  return faces.new(faces.on_plane(plane, side, left, bottom, points), uvs)
end

local function new_billboard(x, y)
  local _, point = camera.find_face(shown, x, y)

  point = point or plane_point(x, y, plane)
  if point == nil then return nil end

  local pivot = {}

  for axis = 1, 3 do pivot[axis] = vectors.round_to(point[axis], PIXEL) end

  return building.billboard(pivot, area, image)
end

-- What draws a face like this one.
local function area_of(face)
  local face_plane, side = faces.find_plane(face)
  if face_plane == nil then return brush.find(image, face.uvs) end

  local positions = {}

  for i, point in face.points do positions[i] = { faces.find_position(face_plane, side, point) } end

  return brush.find(image, face.uvs, positions)
end

local function pick(x, y)
  local face = camera.find_face(shown, x, y)
  if face == nil then return end

  local face_plane = faces.find_plane(face)

  if face_plane then
    levels[face_plane.axis] = face_plane.level
    choose_plane(face_plane.axis)
  end

  area = area_of(face)
  is_erasing = false
  tool = tool_before
end

local function draw_line(column, row, draw_cell)
  local width, height = column - stroke.last_column, row - stroke.last_row
  local steps = math.max(math.abs(width), math.abs(height), 1)

  for i = 0, steps do
    local part = i / steps
    draw_cell(math.round(stroke.last_column + width * part), math.round(stroke.last_row + height * part))
  end
end

-- Fills an area with tiles, or erases it. It counts in steps from where the stroke started.
local function fill(first_column, first_row, last_column, last_row)
  local width, height = step_size(stroke.plane)
  local left, bottom = stroke.left + first_column * width, stroke.bottom + first_row * height
  local columns, rows = last_column - first_column + 1, last_row - first_row + 1

  -- Two triangles can share a cell, so a new tile leaves them.
  faces.remove_inside(
    all, stroke.plane, stroke.side, left, bottom, columns * width, rows * height,
    not is_erasing and brush.is_triangle(area)
  )

  if is_erasing then return end

  for column = 0, columns - 1 do
    for row = 0, rows - 1 do
      faces.put(all, new_tile(stroke.side, left + column * width, bottom + row * height))
    end
  end
end

local function paint_face(face)
  return faces.new(face.points, brush.uvs(area, image, #face.points), face.pivot)
end

-- It only finds faces from before the stroke, so erasing does not go through to the ones behind.
local function change_face(x, y)
  local face = camera.find_face(stroke.shown, x, y)

  if face and is_erasing and tool == BLOCK then
    building.dig(all, face)
  elseif face and is_erasing then
    faces.erase(all, face)
  elseif face and stroke.selection[face] then
    all, selection = selecting.change(all, selection, paint_face)
  elseif face then
    faces.put(all, paint_face(face))
  end
end

local function add_block(column, row)
  if stroke.is_done[column .. " " .. row] then return end

  stroke.is_done[column .. " " .. row] = true

  local width, height = step_size(stroke.plane)
  local left, bottom = stroke.left + column * width, stroke.bottom + row * height

  building.add_block(all, building.block_faces(stroke.plane, stroke.side, left, bottom, area, image))
end

local function draw_cells(x, y)
  local point = plane_point(x, y, stroke.plane)
  if point == nil or stroke.left == nil then return end

  local width, height = step_size(stroke.plane)
  local right, up = faces.find_position(stroke.plane, stroke.side, point)
  local column, row = (right - stroke.left) // width, (up - stroke.bottom) // height

  -- A straight line from the first tile.
  if stroke.axis then
    if stroke.axis == faces.PLANE_AXES[stroke.plane.axis][1] then row = 0 else column = 0 end

    all, stroke.is_done = table.clone(stroke.all), {}
    stroke.last_column, stroke.last_row = 0, 0
  end

  if tool == SQUARE then
    all = table.clone(stroke.all)
    fill(math.min(column, 0), math.min(row, 0), math.max(column, 0), math.max(row, 0))
  elseif tool == BLOCK then
    draw_line(column, row, add_block)
  else
    draw_line(column, row, function(line_column, line_row) fill(line_column, line_row, line_column, line_row) end)
  end

  stroke.last_column, stroke.last_row = column, row
end

local function pull(x, y)
  if stroke.face == nil then return end

  local movement, is_outside = shaping.pull_movement(stroke.face, x - stroke.x, y - stroke.y, PIXEL)
  local pulled = selection[stroke.face] and stroke.selected or { stroke.face }

  all, stroke.movement, stroke.pulled = table.clone(stroke.all), movement, nil

  if vectors.dot(movement, movement) > 0 then
    stroke.pulled = building.pull(all, pulled, movement, is_outside, area, image)
  end
end

local function without(list, removed)
  local result = {}

  for _, face in list do
    if not removed[face] then table.insert(result, face) end
  end

  return result
end

local function without_billboards(list)
  local result = {}

  for _, face in list do
    if face.pivot == nil then table.insert(result, face) end
  end

  return result
end

-- The distance is how much closer the mouse is to the middle.
local function inset(x, y)
  if stroke.face == nil or stroke.face.pivot then return end

  local list = selection[stroke.face] and without_billboards(stroke.selected) or { stroke.face }
  local low, high = faces.range(list)
  local center_x, center_y, _, far = camera.project(vectors.add(low, vectors.add(high, low, -1), 0.5))
  if center_x == nil then return end

  local old_distance = math.sqrt((stroke.x - center_x) ^ 2 + (stroke.y - center_y) ^ 2)
  local new_distance = math.sqrt((x - center_x) ^ 2 + (y - center_y) ^ 2)
  local pixels = math.round((old_distance - new_distance) * camera.pixel_size() * far / camera.distance / PIXEL)

  all, stroke.inner, stroke.pixels = stroke.all, nil, nil

  while pixels > 0 do
    local inner, ring = cutting.inset(list, pixels * PIXEL)

    if inner then
      all = without(stroke.all, selecting.from_list(list))
      table.move(inner, 1, #inner, #all + 1, all)
      table.move(ring, 1, #ring, #all + 1, all)
      stroke.inner, stroke.pixels = inner, pixels
      return
    end

    pixels -= 1
  end
end

local function find_loop(x, y)
  local face, point = camera.find_face(shown, x, y)
  if face == nil or face.pivot then return nil end

  local list = selection[face] and selecting.to_list(all, selection) or all

  return cutting.find_loop(without_billboards(list), face, point, PIXEL)
end

local function cut(x, y)
  local cuts = find_loop(x, y)
  if cuts == nil then return end

  local new_selection = {}

  all = without(all, cuts)

  for face, pieces in cuts do
    table.move(pieces, 1, #pieces, #all + 1, all)
    if selection[face] then new_selection[pieces[1]], new_selection[pieces[2]] = true, true end
  end

  for face in selection do
    if not cuts[face] then new_selection[face] = true end
  end

  selection = new_selection
  update_mesh()
  finish_change()
end

local function has_moved(x, y)
  return math.max(math.abs(x - stroke.x), math.abs(y - stroke.y)) >= SMALLEST_DRAG
end

-- The selection moves on a plane like the one that is chosen, through the point under the mouse.
local function move_selection(x, y)
  local movement

  if stroke.axis then
    movement = camera.axis_movement(stroke.point, stroke.axis, x - stroke.x, y - stroke.y)
  else
    local point = plane_point(x, y, stroke.move_plane)
    if point == nil then return end

    movement = vectors.add(point, stroke.point, -1)
  end

  stroke.movement = vectors.snap(movement, PIXEL)
  all, selection = selecting.move(stroke.all, stroke.selection, stroke.movement)
end

-- Moving points keeps the faces in the same order.
local function shape(x, y)
  if stroke.handle == nil then return end

  all = shaping.move(stroke.all, stroke.handle, x - stroke.x, y - stroke.y, PIXEL, stroke.axis)
  stroke.movement = stroke.handle.movement
  selection = {}

  for i, face in stroke.all do
    if stroke.selection[face] then selection[all[i]] = true end
  end
end

local function start_stroke(x, y)
  if tool == PICKER then
    pick(x, y)
    return
  elseif tool == CUT then
    cut(x, y)
    return
  end

  local face, face_point = camera.find_face(shown, x, y)
  local stroke_plane, side = plane, camera_side(plane)

  if face and face.pivot and tool == PULL then face = nil end
  if tool == BLOCK then stroke_plane, side = block_plane(x, y) end

  local point = plane_point(x, y, stroke_plane)
  ---@type any
  local handle = tool == SHAPE and shaping.find_handle(shown, selection, x, y) or nil

  stroke = {
    x = x, y = y, all = table.clone(all), shown = shown, plane = stroke_plane, side = side,
    face = face, is_done = {}, selection = selection, selected = selecting.to_list(all, selection),
    handle = handle,
  }

  if point then
    stroke.left, stroke.bottom = find_corner(stroke_plane, side, point)
    stroke.last_column, stroke.last_row = 0, 0
  end

  if handle then
    stroke.start = handle.face.pivot or handle.points[1]
  elseif stroke.left and (tool == PENCIL or tool == SQUARE or tool == BLOCK) and not is_erasing then
    local width, height = step_size(stroke_plane)
    local center = { { width / 2, height / 2 } }

    stroke.start = faces.on_plane(stroke_plane, side, stroke.left, stroke.bottom, center)[1]
    stroke.fixed_axis = stroke_plane.axis
  end

  if tool == SELECT and face and selection[face] and not key("shift") then
    stroke.point, stroke.start = face_point, face_point
    stroke.move_plane = { axis = plane.axis, level = face_point[plane.axis] }
  end

  if tool == BILLBOARD and not is_erasing then
    local billboard = new_billboard(x, y)
    if billboard then faces.put(all, billboard) end
  end
end

local function continue_stroke(x, y)
  if x == stroke.last_x and y == stroke.last_y then return end

  stroke.last_x, stroke.last_y = x, y

  if tool == SELECT then
    if stroke.point then stroke.is_moving = stroke.is_moving or has_moved(x, y) end
    if stroke.is_moving then move_selection(x, y) end
  elseif tool == SHAPE then
    shape(x, y)
  elseif tool == PULL then
    pull(x, y)
  elseif tool == INSET then
    inset(x, y)
  elseif tool == PAINT or is_erasing and tool ~= SQUARE then
    change_face(x, y)
  elseif tool ~= BILLBOARD then
    draw_cells(x, y)
  end

  update_mesh()
end

local function finish_selecting(x, y)
  if stroke.is_moving then return end
  if not key("shift") then selection = {} end

  if has_moved(x, y) then
    selection = selecting.with_rectangle(all, shown, selection, stroke.x, stroke.y, x, y)
  elseif stroke.face then
    selection = selecting.with_face(all, selection, stroke.face, not selection[stroke.face])
  end
end

local function is_same_model(a, b)
  if #a ~= #b then return false end

  for i, face in a do
    if face.bytes ~= b[i].bytes then return false end
  end

  return true
end

local function use_view()
  local x, y, buttons = mouse()

  if stroke == nil and ui.pressed(0, VIEW_TOP, VIEW_WIDTH, VIEW_HEIGHT) then
    start_stroke(x, y)
  end

  if stroke == nil then
    return
  elseif bit32.btest(buttons, camera.LEFT_BUTTON) then
    continue_stroke(x, y)
    return
  end

  if tool == SELECT then finish_selecting(x, y) end

  local changed = stroke.pulled or stroke.inner
  if changed then selection = has_selection() and selecting.from_list(changed) or {} end

  all = faces.without_flat(all)
  selection = selecting.from_list(selecting.to_list(all, selection))
  update_mesh()

  if not is_same_model(all, stroke.all) then finish_change() end

  stroke = nil
end

-- Every cell is as big as a new tile.
local function draw_grid()
  local first, second = table.unpack(faces.PLANE_AXES[plane.axis])
  local cell, center = {}, {}

  cell[first], cell[second] = step_size(plane)
  center[plane.axis] = plane.level

  for _, axis in { first, second } do
    -- Lines that are too close together would fill the whole plane.
    while cell[axis] / camera.pixel_size() < SMALLEST_CELL do cell[axis] *= 2 end

    center[axis] = vectors.round_to(camera.target[axis], cell[axis])
  end

  for _, axes in { { first, second }, { second, first } } do
    local across, along = axes[1], axes[2]
    local pieces = 2 * GRID_LINES * math.ceil(cell[along])

    for i = -GRID_LINES, GRID_LINES do
      local from, to = table.clone(center), table.clone(center)

      from[across] += i * cell[across]
      to[across] += i * cell[across]
      from[along] -= GRID_LINES * cell[along]
      to[along] += GRID_LINES * cell[along]
      camera.draw_line(from, to, from[across] == 0 and MIDDLE_COLOR or BUTTON_COLOR, pieces, 1.05)
    end
  end
end

local function draw_lines_around(face, color)
  for i, point in face.points do
    camera.draw_line(point, face.points[i % #face.points + 1], color, 1)
  end
end

-- A billboard also shows its plane in the file.
local function draw_outline(face)
  if face.source and face.source.pivot then draw_lines_around(face.source, PIVOT_COLOR) end

  draw_lines_around(face, CURSOR_COLOR)
end

local function draw_new_faces(new_faces)
  for i, face in new_faces do new_faces[i] = face.pivot and faces.turned(face, camera.angle) or face end

  drawmesh(faces.to_mesh(new_faces, image.texture), 0, 0, 0)

  for _, face in new_faces do draw_outline(face) end
end

local function draw_selection()
  for _, face in shown do
    if selection[face.source or face] then draw_outline(face) end
  end

  if edited == nil or edited.selection ~= selection then return end

  for i in edited.chosen do draw_lines_around(edited.faces[i], CHOSEN_COLOR) end
end

local function draw_axis()
  local from, to = table.clone(stroke.start), table.clone(stroke.start)

  from[stroke.axis] -= AXIS_LENGTH
  to[stroke.axis] += AXIS_LENGTH
  camera.draw_line(from, to, CURSOR_COLOR, AXIS_LENGTH)
end

-- What a click would change.
local function draw_cursor(x, y)
  local _, _, face = camera.find_face(shown, x, y)

  if stroke and stroke.axis then draw_axis() end

  if tool == SHAPE then
    local handle = stroke and stroke.handle or not stroke and shaping.find_handle(shown, selection, x, y)
    if handle and handle.face.pivot and not stroke then draw_outline(face) end
    if handle then shaping.draw(handle) end
  elseif tool == SELECT then
    if stroke and stroke.point == nil then
      rect(math.min(stroke.x, x), math.min(stroke.y, y), math.abs(x - stroke.x), math.abs(y - stroke.y), CURSOR_COLOR)
    end
  elseif tool == CUT then
    local _, lines = find_loop(x, y)

    for _, ends in lines or {} do camera.draw_line(ends[1], ends[2], CURSOR_COLOR, 1) end
  elseif tool == INSET and stroke then
    for _, inner_face in stroke.inner or { stroke.face } do draw_lines_around(inner_face, CURSOR_COLOR) end
  elseif is_erasing or tool == PAINT or tool == PICKER or tool == PULL or tool == INSET then
    if face and not stroke then draw_outline(face) end
  elseif stroke then
    return
  elseif tool == BILLBOARD then
    local billboard = new_billboard(x, y)
    if billboard then draw_new_faces({ billboard }) end
  else
    local cell_plane, side = plane, camera_side(plane)
    if tool == BLOCK then cell_plane, side = block_plane(x, y) end

    local point = plane_point(x, y, cell_plane)
    if point == nil then return end

    local left, bottom = find_corner(cell_plane, side, point)

    if tool == BLOCK then
      draw_new_faces(building.block_faces(cell_plane, side, left, bottom, area, image))
    else
      draw_new_faces({ new_tile(side, left, bottom) })
    end
  end
end

local function draw_view()
  local x, y, buttons = mouse()

  if shown_angle ~= camera.angle and has_billboard() then update_mesh() end

  clip(0, VIEW_TOP, VIEW_WIDTH, VIEW_HEIGHT)
  fillrect(0, VIEW_TOP, VIEW_WIDTH, VIEW_HEIGHT, BACKGROUND_COLOR)
  scenelight(is_lit, 0.8, 0.8)

  if mesh then drawmesh(mesh, 0, 0, 0) end
  if is_grid_shown then draw_grid() end
  if tool ~= PENCIL and tool ~= SQUARE and tool ~= BLOCK and tool ~= BILLBOARD then draw_selection() end
  if stroke or buttons == 0 and is_mouse_in_view() then draw_cursor(x, y) end

  clip()
end

local function icon_button(name, icon, number, top, is_selected)
  local x = ICONS_LEFT + number % ICONS_PER_ROW * (ICON_SIZE + 1)
  local y = top + number // ICONS_PER_ROW * (ICON_SIZE + 2)
  local options = { is_selected = is_selected, color = BUTTON_COLOR, hint = name }

  return ui.icon_button(icons, icon, x, y, ICON_SIZE, ICON_SIZE, options)
end

local function draw_icons()
  for i, choice in TOOLS do
    if icon_button(choice[1], choice[3], i - 1, TOOLS_TOP, choice[1] == tool) then select_tool(choice[1]) end
  end

  if icon_button("Eraser", ERASER_ICON, #TOOLS, TOOLS_TOP, is_erasing) then is_erasing = not is_erasing end

  for i, choice in PLANES do
    if icon_button(choice[1], FIRST_PLANE_ICON + i - 1, i - 1, PLANES_TOP, choice[3] == plane.axis) then
      choose_plane(choice[3])
    end
  end

  if icon_button("Triangle", TRIANGLE_ICON, #PLANES, PLANES_TOP, brush.is_triangle(area)) then change_shape() end
  if icon_button("Turn", TURN_ICON, 0, TURN_TOP) then turn() end
  if icon_button("Flip", FLIP_ICON, 1, TURN_TOP, area.is_flipped) then flip() end
end

-- With Select, the sheet is an editor for the areas of the selected faces.
local function find_edited()
  if tool ~= SELECT or not has_selection() then return nil end
  if edited and edited.selection == selection then return edited end

  local result = { faces = selecting.to_list(all, selection), selection = selection, areas = {}, chosen = {} }

  for i, face in result.faces do result.areas[i] = brush.from_uvs(image, face.uvs) end

  area = area_of(result.faces[1])

  return result
end

local function change_areas(areas)
  local face_areas = {}

  for i, face in edited.faces do face_areas[face] = areas[i] end

  all, selection = selecting.change(all, selection, function(face)
    return faces.new(face.points, brush.uvs(face_areas[face], image, #face.points), face.pivot)
  end)

  edited.faces, edited.selection = selecting.to_list(all, selection), selection
  edited.areas = areas
  edited.is_changed = true
  update_mesh()
end

local function edit_areas()
  local areas, chosen = sheet.edit(image, edited.areas, edited.chosen)

  if areas ~= edited.areas then change_areas(areas) end

  edited.chosen = chosen

  if edited.is_changed and not sheet.is_held() then
    edited.is_changed = false
    finish_change()
  end
end

local function use_sheet()
  sheet.scroll(image)
  edited = find_edited()

  if edited then
    if stroke == nil then edit_areas() end
    sheet.draw(image, edited.areas, edited.chosen)
    return
  end

  if stroke == nil then
    local new_area = sheet.choose(image, area)

    if new_area ~= area then is_erasing = false end
    area = new_area
  end

  sheet.draw(image, { area }, { true })
end

local function status_text()
  local name = stroke and stroke.axis and tool .. " " .. AXIS_NAMES[stroke.axis] or tool

  if stroke and stroke.movement then
    local x, y, z = table.unpack(stroke.movement)
    return string.format("%s  %d %d %d px", name, x / PIXEL, y / PIXEL, z / PIXEL)
  elseif stroke and stroke.pixels then
    return name .. "  " .. stroke.pixels .. " px"
  elseif sheet.is_dragging() and edited == nil then
    local left, top, right, bottom = brush.range(area)
    return string.format("%dx%d px", right - left, bottom - top)
  end

  return name .. "  " .. PLANE_NAMES[plane.axis] .. " " .. plane.level / PIXEL .. " px"
end

function _draw()
  clear(PANEL_COLOR)
  ui.start()
  camera.use()
  use_view()
  draw_view()
  uiplus.title_bar(path, is_changed, menu_choices())

  if ui.icon_button(icons, SAVE_ICON, SAVE_LEFT, 0, ICON_SIZE, ICON_SIZE, { color = SAVE_COLOR, hint = "Save" }) then
    save()
  end

  draw_icons()
  use_sheet()
  ui.status(status_text(), (mesh and mesh.count or 0) .. " triangles")
  ui.finish()
end
