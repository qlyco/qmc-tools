-- Blocks, pulled faces and billboards.
local brush = include("brush.lua")
local faces = include("faces.lua")
local vectors = include("vectors.lua")

local SAME_PLACE = 0.001
local SAME_DIRECTION = 0.001

local building = {}

-- Two faces that look at each other are inside of the model, so both go away.
local function add_solid(all, face)
  local i = faces.find(all, face.opposite_key)

  if i then table.remove(all, i) else faces.put(all, face) end
end

-- A side of a box, { low, size }. front is 1 or -1, for the direction that the front of the points looks in.
local function side_points(box, axis, side, front)
  local axes = faces.PLANE_AXES[axis]
  local to_right, to_top = faces.plane_directions(axis, front)
  local width, height = box.size[axes[1]], box.size[axes[2]]
  local left = to_right > 0 and box.low[axes[1]] or -box.low[axes[1]] - width
  local bottom = to_top > 0 and box.low[axes[2]] or -box.low[axes[2]] - height
  local level = side > 0 and box.low[axis] + box.size[axis] or box.low[axis]

  return faces.rectangle({ axis = axis, level = level }, front, left, bottom, width, height)
end

local function for_each_side(use_side)
  for axis = 1, 3 do
    use_side(axis, 1)
    use_side(axis, -1)
  end
end

-- How much of a plane a block covers. Seen from above, it's a square.
function building.block_size(plane, area)
  local width, height = brush.size(area)

  return width, plane.axis == 2 and width or height
end

-- The faces of a block in front of a plane.
function building.block_faces(plane, side, left, bottom, area, image)
  local width, height = brush.size(area)
  local axes = faces.PLANE_AXES[plane.axis]
  local to_right, to_top = faces.plane_directions(plane.axis, side)
  local box = { low = { 0, 0, 0 }, size = { width, height, width } }
  local uvs = brush.uvs(brush.around(area), image, 4)
  local result = {}

  box.low[plane.axis] = side > 0 and plane.level or plane.level - box.size[plane.axis]
  box.low[axes[1]] = to_right > 0 and left or -left - box.size[axes[1]]
  box.low[axes[2]] = to_top > 0 and bottom or -bottom - box.size[axes[2]]

  for_each_side(function(axis, block_side)
    table.insert(result, faces.new(side_points(box, axis, block_side, block_side), uvs))
  end)

  return result
end

function building.add_block(all, block)
  for _, face in block do add_solid(all, face) end
end

-- Removes the block behind a face, which is as deep as the face is wide. Where it touched others, they get a face.
function building.dig(all, face)
  local plane, side = faces.find_plane(face)
  if plane == nil or faces.find(all, face.key) == nil then return end

  local low, high = faces.range({ face })
  local box = { low = low, size = vectors.add(high, low, -1) }
  local depth = box.size[plane.axis == 1 and 3 or 1]

  box.size[plane.axis] = depth
  if side > 0 then box.low[plane.axis] -= depth end

  for_each_side(function(axis, block_side)
    local outside = faces.new(side_points(box, axis, block_side, block_side), face.uvs)

    if faces.find(all, outside.key) then
      faces.remove(all, outside.key)
    else
      faces.put(all, faces.new(side_points(box, axis, block_side, -block_side), face.uvs))
    end
  end)
end

local function to_wall_key(a, b)
  return faces.to_key(a) .. " " .. faces.to_key(b)
end

-- The edges of all quads that go along a direction.
local function find_walls(all, direction)
  local walls = {}

  for _, face in all do
    local is_wall = #face.points == 4 and math.abs(vectors.dot(face.normal, direction)) < SAME_DIRECTION

    for first, point in is_wall and face.pivot == nil and face.points or {} do
      local key = to_wall_key(point, face.points[first % 4 + 1])

      walls[key] = walls[key] or {}
      table.insert(walls[key], { face = face, first = first })
    end
  end

  return walls
end

-- The wall that starts at an edge and looks the other way, the number of its first point there, and its height.
local function find_opposite_wall(walls, a, b, direction)
  for _, wall in walls[to_wall_key(b, a)] or {} do
    local points, first = wall.face.points, wall.first
    local far_a, far_b = points[(first + 1) % 4 + 1], points[(first + 2) % 4 + 1]
    local height = vectors.dot(vectors.add(far_a, a, -1), direction)
    local key = to_wall_key(vectors.add(a, direction, height), vectors.add(b, direction, height))

    if height > 0 and key == to_wall_key(far_a, far_b) then return wall.face, first, height end
  end

  return nil
end

-- Cuts off a part of a wall, starting from the edge between its first point and the next one.
local function shorten(face, first, part)
  local points, uvs = table.clone(face.points), table.clone(face.uvs)
  local second, third, fourth = first % 4 + 1, (first + 1) % 4 + 1, (first + 2) % 4 + 1

  for near, far in { [first] = fourth, [second] = third } do
    points[near] = vectors.between(points[near], points[far], part)
    uvs[near] = vectors.between(uvs[near], uvs[far], part)
  end

  return faces.new(points, uvs)
end

-- A row of a wall. When it's lower than a tile, it has only the part of the picture next to the edge.
local function new_row(a, b, movement, is_outside, part, uvs)
  local far_a, far_b = vectors.add(a, movement, 1), vectors.add(b, movement, 1)
  local top_left, bottom_left, bottom_right, top_right = table.unpack(uvs)

  if is_outside then
    top_left = vectors.between(bottom_left, top_left, part)
    top_right = vectors.between(bottom_right, top_right, part)

    return faces.new({ far_a, a, b, far_b }, { top_left, bottom_left, bottom_right, top_right })
  end

  bottom_left = vectors.between(top_left, bottom_left, part)
  bottom_right = vectors.between(top_right, bottom_right, part)

  return faces.new({ b, far_b, far_a, a }, { top_left, bottom_left, bottom_right, top_right })
end

-- Two walls that look at each other are inside of the model, so a wall that is already there gets shorter.
local function add_wall(all, walls, a, b, direction, length, is_outside, tile_height, uvs)
  local done = 0

  while length - done > SAME_PLACE do
    local low_a, low_b = vectors.add(a, direction, done), vectors.add(b, direction, done)
    local wall, first, wall_height = find_opposite_wall(walls, low_a, low_b, direction)
    local height = math.min(wall_height or tile_height, length - done)

    if wall and wall_height - height > SAME_PLACE then
      all[table.find(all, wall)] = shorten(wall, first, height / wall_height)
    elseif wall then
      table.remove(all, table.find(all, wall))
    else
      local row_movement = vectors.add({ 0, 0, 0 }, direction, height)
      faces.put(all, new_row(low_a, low_b, row_movement, is_outside, height / tile_height, uvs))
    end

    done += height
  end
end

-- Pulls faces out, or pushes them in, and connects them with new tiles. Returns the moved faces.
function building.pull(all, pulled, movement, is_outside, area, image)
  local _, tile_height = brush.size(area)
  local uvs = brush.uvs(brush.around(area), image, 4)
  local length = math.sqrt(vectors.dot(movement, movement))
  local direction = vectors.add({ 0, 0, 0 }, movement, 1 / length)
  local edges, moved = faces.find_edges(pulled), {}

  for _, face in pulled do faces.remove(all, face.key) end

  local walls = find_walls(all, direction)

  for _, users in edges do
    local face, number = users[1].face, users[1].number
    local a, b = face.points[number], face.points[number % #face.points + 1]

    if #users == 1 and face.pivot == nil and faces.to_key(a) ~= faces.to_key(b) then
      add_wall(all, walls, a, b, direction, length, is_outside, tile_height, uvs)
    end
  end

  for i, face in pulled do
    moved[i] = faces.moved(face, movement)
    faces.put(all, moved[i])
  end

  return moved
end

function building.billboard(pivot, area, image)
  local points, uvs = brush.cut_out(area, image)
  local plane = { axis = 3, level = pivot[3] }
  local width = brush.size(area)

  return faces.new(faces.on_plane(plane, -1, pivot[1] - width / 2, pivot[2], points), uvs, pivot)
end

return building
