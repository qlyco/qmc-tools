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

function selecting.from_list(list)
  local selection = {}

  for _, face in list do selection[face] = true end

  return selection
end

-- The faces with their center in a rectangle on the screen, also hidden ones.
function selecting.in_rectangle(all, x1, y1, x2, y2)
  local left, right, top, bottom = math.min(x1, x2), math.max(x1, x2), math.min(y1, y2), math.max(y1, y2)
  local result = {}

  for _, face in all do
    local center = { 0, 0, 0 }

    for _, point in face.points do center = vectors.add(center, point, 1 / #face.points) end

    local x, y = camera.project(center)
    if x and x >= left and x <= right and y >= top and y <= bottom then table.insert(result, face) end
  end

  return result
end

-- Puts new faces in the place of old ones. They also replace other faces at the same position.
function selecting.replace(all, old_faces, new_faces)
  local new_face_of, is_new = {}, {}
  local result = {}

  for i, face in old_faces do
    new_face_of[face] = new_faces[i]
    is_new[new_faces[i].key] = true
  end

  for _, face in all do
    if new_face_of[face] or not is_new[face.key] then table.insert(result, new_face_of[face] or face) end
  end

  return result
end

function selecting.moved(list, movement)
  local result = {}

  for i, face in list do result[i] = faces.moved(face, movement) end

  return result
end

function selecting.changed(list, change_point, is_mirrored)
  local result = {}

  for i, face in list do
    local points, uvs = {}, {}

    for number, point in face.points do
      local new_number = is_mirrored and #face.points + 1 - number or number
      points[new_number], uvs[new_number] = change_point(point), face.uvs[number]
    end

    result[i] = faces.new(points, uvs)
  end

  return result
end

-- center is nil for the middle of the faces.
function selecting.flipped(list, axis, center)
  local low, high = faces.range(list)
  local right = faces.PLANE_AXES[axis][1]
  local sum = center and 2 * center[right] or low[right] + high[right]

  return selecting.changed(list, function(point)
    local flipped = table.clone(point)

    flipped[right] = sum - point[right]

    return flipped
  end, true)
end

return selecting
