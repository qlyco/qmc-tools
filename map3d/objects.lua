-- An object has a name and faces. Objects are never changed, a changed object is a new one.
local faces = include("faces.lua")

local objects = {}

function objects.new(name, list, is_billboard)
  return { name = name, faces = list, is_billboard = is_billboard }
end

function objects.with_faces(object, list)
  return objects.new(object.name, list, object.is_billboard)
end

-- "tree" becomes "tree_2" when there is a tree already.
function objects.free_name(scene, name)
  local is_used = {}
  for _, object in scene do is_used[object.name] = true end

  local base, number = name:gsub("_%d+$", ""), 1

  while is_used[name] do
    number += 1
    name = base .. "_" .. number
  end

  return name
end

-- A billboard always looks at the camera. It turns around the middle of its bottom, like in loadmesh.
function objects.seen_faces(object, angle)
  if not object.is_billboard or #object.faces == 0 then return object.faces end

  local low, high = faces.range(object.faces)
  local center_x, center_z = (low[1] + high[1]) / 2, (low[3] + high[3]) / 2
  local result = {}

  for i, face in object.faces do
    local points = {}

    for number, point in face.points do
      local x, z = point[1] - center_x, point[3] - center_z
      points[number] = {
        center_x + x * math.cos(angle) + z * math.sin(angle), point[2],
        center_z - x * math.sin(angle) + z * math.cos(angle),
      }
    end

    result[i] = faces.new(points, face.uvs)
  end

  return result
end

return objects
