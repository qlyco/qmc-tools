-- Tools that add points, but don't change how the model looks.
local faces = include("faces.lua")
local vectors = include("vectors.lua")

-- A corner this sharp has no space for an inset. It's the cosine between the edges.
local SHARPEST = -0.99

local cutting = {}

-- Where a point is on an edge, from 0 to 1.
local function part_of_edge(a, b, point)
  local edge = vectors.add(b, a, -1)
  local length = vectors.dot(edge, edge)

  return length > 0 and math.clamp(vectors.dot(vectors.add(point, a, -1), edge) / length, 0, 1) or 0
end

-- The closest edge of a face, and where to cut it, in steps of a size. Nothing when it's too short.
local function find_cut(face, point, size)
  local first, part, shortest = nil, 0, math.huge

  for i, a in face.points do
    local b = face.points[i % #face.points + 1]
    local new_part = part_of_edge(a, b, point)
    local difference = vectors.add(point, vectors.between(a, b, new_part), -1)
    local distance = vectors.dot(difference, difference)

    if distance < shortest and faces.to_key(a) ~= faces.to_key(b) then
      first, part, shortest = i, new_part, distance
    end
  end

  if first == nil then return nil end

  local edge = vectors.add(face.points[first % #face.points + 1], face.points[first], -1)
  local steps = math.round(math.sqrt(vectors.dot(edge, edge)) / size)
  if steps < 2 then return nil end

  return first, math.clamp(math.round(part * steps), 1, steps - 1) / steps
end

local function with_changed(face, changes)
  local points, uvs = table.clone(face.points), table.clone(face.uvs)

  for i, change in changes do points[i], uvs[i] = change.point, change.uv end

  return faces.new(points, uvs)
end

-- Cuts a face from an edge to the other side: the opposite edge of a quad, or the opposite corner of a triangle.
local function cut_face(face, first, part)
  local count = #face.points
  local a, b, c, d = first, first % count + 1, (first + 1) % count + 1, (first + 2) % count + 1
  local start = {
    point = vectors.between(face.points[a], face.points[b], part), uv = vectors.between(face.uvs[a], face.uvs[b], part),
  }

  if count == 3 then
    return { with_changed(face, { [b] = start }), with_changed(face, { [a] = start }) }, start.point, face.points[c]
  end

  local finish = {
    point = vectors.between(face.points[d], face.points[c], part), uv = vectors.between(face.uvs[d], face.uvs[c], part),
  }

  return {
    with_changed(face, { [b] = start, [c] = finish }), with_changed(face, { [a] = start, [d] = finish }),
  }, start.point, finish.point, c, d
end

-- Cuts an edge loop through the quads next to each other. Returns the new faces for each cut face, and the lines.
function cutting.find_loop(list, face, point, size)
  local first, first_part = find_cut(face, point, size)
  if first == nil then return nil end

  local edges, cuts, lines = faces.find_edges(list), {}, {}
  local next_edges = { { a = face.points[first], b = face.points[first % #face.points + 1], part = first_part } }

  while #next_edges > 0 do
    local edge = table.remove(next_edges)

    for _, user in edges[faces.to_edge_key(edge.a, edge.b)] do
      if cuts[user.face] == nil then
        local is_same_way = faces.to_key(user.face.points[user.number]) == faces.to_key(edge.a)
        local part = is_same_way and edge.part or 1 - edge.part
        local pieces, start, finish, c, d = cut_face(user.face, user.number, part)

        cuts[user.face] = pieces
        table.insert(lines, { start, finish })

        if c then table.insert(next_edges, { a = user.face.points[d], b = user.face.points[c], part = part }) end
      end
    end
  end

  return cuts, lines
end

-- The position in the image for a point of a flat face.
local function uv_at(face, point)
  local best, best_outside = face.uvs[1], math.huge

  for i = 2, #face.points - 1 do
    local a, b, c = face.points[1], face.points[i], face.points[i + 1]
    local to_b, to_c, to_point = vectors.add(b, a, -1), vectors.add(c, a, -1), vectors.add(point, a, -1)
    local bb, bc, cc = vectors.dot(to_b, to_b), vectors.dot(to_b, to_c), vectors.dot(to_c, to_c)
    local pb, pc = vectors.dot(to_point, to_b), vectors.dot(to_point, to_c)
    local whole = bb * cc - bc * bc

    -- Barycentric coordinates: https://en.wikipedia.org/wiki/Barycentric_coordinate_system
    if whole > 0 then
      local v, w = (cc * pb - bc * pc) / whole, (bb * pc - bc * pb) / whole
      local outside = math.max(-v, -w, v + w - 1, 0)

      if outside < best_outside then
        local uv_a, uv_b, uv_c = face.uvs[1], face.uvs[i], face.uvs[i + 1]

        best_outside = outside
        best = {
          uv_a[1] + v * (uv_b[1] - uv_a[1]) + w * (uv_c[1] - uv_a[1]),
          uv_a[2] + v * (uv_b[2] - uv_a[2]) + w * (uv_c[2] - uv_a[2]),
        }
      end
    end
  end

  return best
end

-- The edges around faces, with the direction to the inside.
local function find_outline(list)
  local outline, edges = {}, faces.find_edges(list)

  for _, face in list do
    for i, a in face.points do
      local b = face.points[i % #face.points + 1]

      if #edges[faces.to_edge_key(a, b)] == 1 and faces.to_key(a) ~= faces.to_key(b) then
        local inside = vectors.cross(vectors.add(b, a, -1), face.normal)
        local length = math.sqrt(vectors.dot(inside, inside))

        table.insert(outline, { face = face, a = a, b = b, inside = vectors.add({ 0, 0, 0 }, inside, 1 / length) })
      end
    end
  end

  return outline
end

-- How far a corner moves, so that it's equally far away from both of its edges.
local function corner_movement(first, second, distance)
  local cosine = vectors.dot(first, second)

  return vectors.add({ 0, 0, 0 }, vectors.add(first, second, 1), distance / (1 + cosine))
end

-- Moves the outline of faces to the inside, with a quad for each edge between the old and the new outline.
-- Returns the inner faces and the quads. Nothing when there is no space.
function cutting.inset(list, distance)
  local outline, insides, moved = find_outline(list), {}, {}
  if #outline == 0 then return nil end

  for _, edge in outline do
    for _, point in { edge.a, edge.b } do
      local key = faces.to_key(point)

      insides[key] = insides[key] or { point = point }
      table.insert(insides[key], edge.inside)
    end
  end

  for key, corner in insides do
    if #corner ~= 2 or vectors.dot(corner[1], corner[2]) < SHARPEST then return nil end

    moved[key] = vectors.add(corner.point, corner_movement(corner[1], corner[2], distance), 1)
  end

  local inner, ring = {}, {}

  for i, face in list do
    local changes = {}

    for number, point in face.points do
      local new_point = moved[faces.to_key(point)]
      if new_point then changes[number] = { point = new_point, uv = uv_at(face, new_point) } end
    end

    inner[i] = with_changed(face, changes)
  end

  for _, edge in outline do
    local a, b = moved[faces.to_key(edge.a)], moved[faces.to_key(edge.b)]
    if vectors.dot(vectors.add(b, a, -1), vectors.add(edge.b, edge.a, -1)) <= 0 then return nil end

    local points, uvs = { edge.a, edge.b, b, a }, {}

    for i, point in points do uvs[i] = uv_at(edge.face, point) end

    table.insert(ring, faces.new(points, uvs))
  end

  return inner, ring
end

return cutting
