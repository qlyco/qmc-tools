-- A face has points and the positions of these points in the image, from 0 to 1.
-- Faces are never changed, a changed face is a new one.
-- The faces of a billboard also have a pivot, the middle of its bottom.
local vectors = include("vectors.lua")

local faces = {}

local FIRST_TEXTURE = 32
local SAME_PLACE = 0.001
local TRIANGLE_FORMAT = "<" .. ("f"):rep(16)

-- The axes to the right and up on a plane, for each axis that it is on.
faces.PLANE_AXES = { { 3, 2 }, { 1, 3 }, { 1, 2 } }

function faces.to_key(point)
  return string.format(
    "%d %d %d", math.round(point[1] / SAME_PLACE), math.round(point[2] / SAME_PLACE), math.round(point[3] / SAME_PLACE)
  )
end

function faces.to_edge_key(a, b)
  local first, second = faces.to_key(a), faces.to_key(b)
  if first > second then first, second = second, first end

  return first .. " " .. second
end

local function to_bytes(points, uvs)
  local bytes = {}

  for i = 2, #points - 1 do
    local a, b, c = points[1], points[i], points[i + 1]

    table.insert(bytes, string.pack(TRIANGLE_FORMAT,
      a[1], a[2], a[3], b[1], b[2], b[3], c[1], c[2], c[3], FIRST_TEXTURE,
      uvs[1][1], uvs[1][2], uvs[i][1], uvs[i][2], uvs[i + 1][1], uvs[i + 1][2]
    ))
  end

  return table.concat(bytes)
end

-- Faces with the same key are at the same place and look in the same direction.
function faces.new(points, uvs, pivot)
  local normal = vectors.normal(points) or { 0, 0, 0 }
  local keys = {}

  for i, point in points do keys[i] = faces.to_key(point) end

  table.sort(keys)

  local place = (pivot and "billboard " or "") .. table.concat(keys, " ")

  return {
    points = points, uvs = uvs, pivot = pivot, normal = normal, bytes = to_bytes(points, uvs),
    key = place .. " " .. faces.to_key(normal),
    opposite_key = place .. " " .. faces.to_key(vectors.add({ 0, 0, 0 }, normal, -1)),
  }
end

function faces.moved(face, movement)
  local points = {}

  for i, point in face.points do points[i] = vectors.add(point, movement, 1) end

  return faces.new(points, face.uvs, face.pivot and vectors.add(face.pivot, movement, 1))
end

-- The same face, but only visible from the other side.
function faces.reversed(face)
  local points, uvs = {}, {}

  for i, point in face.points do
    points[#face.points + 1 - i], uvs[#face.points + 1 - i] = point, face.uvs[i]
  end

  return faces.new(points, uvs)
end

-- A bent face has a fold between two corners. This one has it between the other two.
function faces.with_other_fold(face)
  local points, uvs = {}, {}

  for i = 1, #face.points do
    points[i], uvs[i] = face.points[i % #face.points + 1], face.uvs[i % #face.points + 1]
  end

  return faces.new(points, uvs)
end

-- A billboard as the camera sees it.
function faces.turned(face, angle)
  local points = {}

  for i, point in face.points do
    local distance = point[1] - face.pivot[1]
    points[i] = {
      face.pivot[1] + distance * math.cos(angle), point[2], face.pivot[3] - distance * math.sin(angle),
    }
  end

  return { points = points, uvs = face.uvs, bytes = to_bytes(points, face.uvs), source = face }
end

function faces.is_same_billboard(a, b)
  return a.pivot and b.pivot and faces.to_key(a.pivot) == faces.to_key(b.pivot)
end

-- The edges of all faces, with the faces that they belong to.
function faces.find_edges(list)
  local edges = {}

  for _, face in list do
    for i, a in face.points do
      local key = faces.to_edge_key(a, face.points[i % #face.points + 1])

      edges[key] = edges[key] or {}
      table.insert(edges[key], { face = face, number = i })
    end
  end

  return edges
end

-- 1 or -1, for the directions to the right and up when looking at this side of a plane.
function faces.plane_directions(axis, side)
  if axis == 1 then return side, 1 end
  if axis == 2 then return 1, side end

  return -side, 1
end

-- How far a point is to the right and up, when looking at this side of a plane, { axis, level }.
function faces.find_position(plane, side, point)
  local axes = faces.PLANE_AXES[plane.axis]
  local to_right, to_top = faces.plane_directions(plane.axis, side)

  return point[axes[1]] * to_right, point[axes[2]] * to_top
end

-- Puts points on a plane. They say how far they are to the right and up from left and bottom.
-- side is 1 or -1, the side with the front.
function faces.on_plane(plane, side, left, bottom, points)
  local axes = faces.PLANE_AXES[plane.axis]
  local to_right, to_top = faces.plane_directions(plane.axis, side)
  local result = {}

  for i, point in points do
    result[i] = { 0, 0, 0 }
    result[i][plane.axis] = plane.level
    result[i][axes[1]], result[i][axes[2]] = (left + point[1]) * to_right, (bottom + point[2]) * to_top
  end

  return result
end

function faces.rectangle(plane, side, left, bottom, width, height)
  return faces.on_plane(plane, side, left, bottom, { { 0, height }, { 0, 0 }, { width, 0 }, { width, height } })
end

-- The plane of a face and the side with its front. Nothing for sloped faces and billboards.
function faces.find_plane(face)
  if face.pivot then return nil end

  for axis = 1, 3 do
    if math.abs(face.normal[axis]) > 1 - SAME_PLACE then
      return { axis = axis, level = face.points[1][axis] }, math.sign(face.normal[axis])
    end
  end

  return nil
end

function faces.find(all, key)
  for i, face in all do
    if face.key == key then return i end
  end

  return nil
end

-- Adds a face, or replaces the one at the same place.
function faces.put(all, face)
  all[faces.find(all, face.key) or #all + 1] = face
end

function faces.remove(all, key)
  local i = faces.find(all, key)
  if i then table.remove(all, i) end
end

function faces.erase(all, face)
  for i = #all, 1, -1 do
    if all[i].key == face.key or faces.is_same_billboard(all[i], face) then table.remove(all, i) end
  end
end

function faces.is_triangle(face)
  local keys, count = {}, 0

  for _, point in face.points do
    local key = faces.to_key(point)
    if keys[key] == nil then count += 1 end
    keys[key] = true
  end

  return count == 3
end

-- Removes the faces that are completely in a rectangle.
function faces.remove_inside(all, plane, side, left, bottom, width, height, keeps_triangles)
  local right, top = left + width + SAME_PLACE, bottom + height + SAME_PLACE

  left, bottom = left - SAME_PLACE, bottom - SAME_PLACE

  local function is_inside(point)
    local x, y = faces.find_position(plane, side, point)
    return x > left and x < right and y > bottom and y < top
  end

  for i = #all, 1, -1 do
    local face_plane, face_side = faces.find_plane(all[i])
    local is_same_plane = face_plane and face_plane.axis == plane.axis and face_side == side
      and math.abs(face_plane.level - plane.level) < SAME_PLACE

    if is_same_plane and not (keeps_triangles and faces.is_triangle(all[i])) then
      local count = 0

      for _, point in all[i].points do
        if is_inside(point) then count += 1 end
      end

      if count == #all[i].points then table.remove(all, i) end
    end
  end
end

-- Billboards only count with their pivot.
function faces.range(list)
  local low, high = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }

  for _, face in list do
    for _, point in face.pivot and { face.pivot } or face.points do
      for axis = 1, 3 do
        low[axis], high[axis] = math.min(low[axis], point[axis]), math.max(high[axis], point[axis])
      end
    end
  end

  return low, high
end

-- Faces that share a moved point follow it, so they stay connected. Billboards only follow their pivot.
-- With only, a table with faces as keys, the other faces stay.
function faces.move_points(all, moved_points, moved_pivots, movement, only)
  local result = {}

  for i, face in all do
    local points, is_moved = {}, false
    local can_move = only == nil or only[face]

    for k, point in face.points do
      local is_point_moved = can_move and moved_points[faces.to_key(point)]
      points[k] = is_point_moved and vectors.add(point, movement, 1) or point
      is_moved = is_moved or is_point_moved
    end

    if face.pivot then
      result[i] = can_move and moved_pivots[faces.to_key(face.pivot)] and faces.moved(face, movement) or face
    else
      result[i] = is_moved and faces.new(points, face.uvs) or face
    end
  end

  return result
end

function faces.without_flat(all)
  local result = {}

  for _, face in all do
    if vectors.normal(face.points) then table.insert(result, face) end
  end

  return result
end

-- The same table that loadmesh returns.
function faces.to_mesh(all, texture)
  local bytes, radius, count = {}, 0, 0

  for i, face in all do
    bytes[i] = face.bytes
    count += #face.points - 2

    for _, point in face.points do radius = math.max(radius, math.sqrt(vectors.dot(point, point))) end
  end

  return { radius = radius, count = count, triangles = table.concat(bytes), textures = { texture } }
end

return faces
