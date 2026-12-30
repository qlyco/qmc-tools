-- A selection is a table with the selected faces as keys.
local camera = include("camera.lua")
local faces = include("faces.lua")
local vectors = include("vectors.lua")

local selecting = {}

function selecting.to_list(all, selection)
  local result = {}

  for _, face in all do
    if selection[face] then table.insert(result, face) end
  end

  return result
end

local function from_list(list)
  local selection = {}

  for _, face in list do selection[face] = true end

  return selection
end

-- A billboard is always selected as a whole.
function selecting.with_face(all, selection, face, is_selected)
  local result = table.clone(selection)

  for _, other in all do
    if other == face or faces.is_same_billboard(other, face) then result[other] = is_selected or nil end
  end

  return result
end

-- Adds every face with its center in a rectangle on the screen, also hidden ones.
function selecting.with_rectangle(all, shown, selection, x1, y1, x2, y2)
  local left, right, top, bottom = math.min(x1, x2), math.max(x1, x2), math.min(y1, y2), math.max(y1, y2)

  for _, face in shown do
    local center = { 0, 0, 0 }

    for _, point in face.points do center = vectors.add(center, point, 1 / #face.points) end

    local x, y = camera.project(center)

    if x and x >= left and x <= right and y >= top and y <= bottom then
      selection = selecting.with_face(all, selection, face.source or face, true)
    end
  end

  return selection
end

-- Replaces the selected faces with changed ones. Returns the new faces and the new selection.
function selecting.change(all, selection, change_face)
  local result, changed = {}, {}

  for _, face in all do
    if not selection[face] then table.insert(result, face) end
  end

  for _, face in selecting.to_list(all, selection) do
    local new_face = change_face(face)

    faces.put(result, new_face)
    table.insert(changed, new_face)
  end

  return result, from_list(changed)
end

function selecting.move(all, selection, movement)
  return selecting.change(all, selection, function(face) return faces.moved(face, movement) end)
end

-- Billboards always look at the camera, so only their place changes.
local function change_points(all, selection, change_point, is_mirrored)
  return selecting.change(all, selection, function(face)
    if face.pivot then
      return faces.moved(face, vectors.add(change_point(face.pivot), face.pivot, -1))
    end

    local points, uvs = {}, {}

    for i, point in face.points do
      local new_number = is_mirrored and #face.points + 1 - i or i
      points[new_number], uvs[new_number] = change_point(point), face.uvs[i]
    end

    return faces.new(points, uvs)
  end)
end

-- A quarter turn on a plane. The center moves half a step when it has to, so the faces stay on whole pixels.
function selecting.turn(all, selection, axis, step)
  local low, high = faces.range(selecting.to_list(all, selection))
  local right, up = faces.PLANE_AXES[axis][1], faces.PLANE_AXES[axis][2]
  local x, y = (low[right] + high[right]) / 2, (low[up] + high[up]) / 2

  local width, height = high[right] - low[right], high[up] - low[up]
  local difference, sum = x - y, x + y

  -- Rounding the other way when it's higher than wide brings it back to the same place after two turns.
  if width ~= height then
    local round = width > height and math.ceil or math.floor
    difference, sum = round(difference / step) * step, round(sum / step) * step
  end

  return change_points(all, selection, function(point)
    local turned = table.clone(point)

    turned[right], turned[up] = difference + point[up], sum - point[right]

    return turned
  end)
end

function selecting.flip(all, selection, axis)
  local low, high = faces.range(selecting.to_list(all, selection))
  local right = faces.PLANE_AXES[axis][1]

  return change_points(all, selection, function(point)
    local flipped = table.clone(point)

    flipped[right] = low[right] + high[right] - point[right]

    return flipped
  end, true)
end

-- Puts the middle of the bottom of copied faces on a point.
function selecting.paste(all, copied, point, step)
  local low, high = faces.range(copied)
  local movement = {
    vectors.round_to(point[1] - (low[1] + high[1]) / 2, step),
    vectors.round_to(point[2] - low[2], step),
    vectors.round_to(point[3] - (low[3] + high[3]) / 2, step),
  }
  local pasted = {}

  for i, face in copied do
    pasted[i] = faces.moved(face, movement)
    faces.put(all, pasted[i])
  end

  return from_list(pasted)
end

selecting.from_list = from_list

return selecting
