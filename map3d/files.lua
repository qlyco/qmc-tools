local faces = include("faces.lua")

local FIRST_LINE = "# Created with map3d"
local BILLBOARD_PREFIX = "billboard_"

local files = {}

-- Files from other programs can have more than one image, which would get lost.
function files.is_own(path)
  return fetch(path):sub(1, #FIRST_LINE) == FIRST_LINE
end

local function folder_of(path)
  return path:match("^.*/") or ""
end

-- Adds a line once, and returns its number.
local function add_once(lines, numbers, line)
  if numbers[line] == nil then
    table.insert(lines, line)
    numbers[line] = #lines
  end

  return numbers[line]
end

function files.store(path, all, image_path)
  local material_path = path:gsub("%.obj$", "") .. ".mtl"
  local material_name = material_path:match("[^/]*$")

  -- Other models can use the same materials.
  if fstat(material_path) and not files.is_own(material_path) then
    error(material_name .. " already exists", 0)
  end

  local points, point_numbers, uvs, uv_numbers, polygons = {}, {}, {}, {}, {}
  local groups, billboards = { { name = "tiles" } }, {}

  for _, face in all do
    local group = groups[1]

    if face.pivot then
      local key = faces.to_key(face.pivot)

      if billboards[key] == nil then
        billboards[key] = { name = BILLBOARD_PREFIX .. #groups }
        table.insert(groups, billboards[key])
      end

      group = billboards[key]
    end

    local corners = {}

    for i, point in face.points do
      local uv = face.uvs[i]
      local point_line = string.format("v %.5g %.5g %.5g", point[1], point[2], -point[3])
      local uv_line = string.format("vt %.6f %.6f", uv[1], 1 - uv[2])

      corners[i] = add_once(points, point_numbers, point_line) .. "/" .. add_once(uvs, uv_numbers, uv_line)
    end

    table.insert(group, "f " .. table.concat(corners, " "))
  end

  for _, group in groups do
    if #group > 0 then
      table.insert(polygons, "o " .. group.name)
      table.move(group, 1, #group, #polygons + 1, polygons)
    end
  end

  if image_path and folder_of(image_path) == folder_of(path) then
    image_path = image_path:match("[^/]*$")
  end

  local lines = { FIRST_LINE, "mtllib " .. material_name }

  for _, group in { points, uvs, { "usemtl tiles" }, polygons } do
    table.move(group, 1, #group, #lines + 1, lines)
  end

  store(path, table.concat(lines, "\n") .. "\n")

  local material = { FIRST_LINE, "newmtl tiles", "Kd 1 1 1" }
  if image_path then table.insert(material, "map_Kd " .. image_path) end

  store(material_path, table.concat(material, "\n") .. "\n")
end

local function find_image(material_path)
  local content = fstat(material_path) and fetch(material_path) or ""
  local name = content:match("map_Kd%s+([^\r\n]+)")

  return name and (name:sub(1, 1) == "/" and name or folder_of(material_path) .. name)
end

-- The pivot is the middle of the bottom.
local function to_billboard(group_faces)
  local low, high, result = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }, {}

  for _, face in group_faces do
    for _, point in face.points do
      for axis = 1, 3 do
        low[axis], high[axis] = math.min(low[axis], point[axis]), math.max(high[axis], point[axis])
      end
    end
  end

  for i, face in group_faces do
    result[i] = faces.new(face.points, face.uvs, { (low[1] + high[1]) / 2, low[2], low[3] })
  end

  return result
end

-- Every billboard is an object in the OBJ file. Returns the faces and the path of the image.
function files.load(path)
  ---@type any[]
  local groups = { { faces = {} } }
  local points, uvs = {}, {}
  local image_path = nil

  for line in fetch(path):gmatch("[^\r\n]+") do
    local keyword, rest = line:match("^%s*(%S+)%s*(.-)%s*$")

    if keyword == "v" then
      local x, y, z = rest:match("^(%S+)%s+(%S+)%s+(%S+)")
      table.insert(points, { tonumber(x), tonumber(y), -tonumber(z) })
    elseif keyword == "vt" then
      local u, v = rest:match("^(%S+)%s+(%S+)")
      table.insert(uvs, { tonumber(u), 1 - tonumber(v) })
    elseif keyword == "o" then
      table.insert(groups, { faces = {}, is_billboard = rest:sub(1, #BILLBOARD_PREFIX) == BILLBOARD_PREFIX })
    elseif keyword == "mtllib" then
      image_path = find_image(folder_of(path) .. rest)
    elseif keyword == "f" then
      local face_points, face_uvs = {}, {}

      for word in rest:gmatch("%S+") do
        local point, uv = tonumber(word:match("^%-?%d+")), tonumber(word:match("^%-?%d+/(%-?%d+)"))

        table.insert(face_points, points[point < 0 and #points + 1 + point or point])
        table.insert(face_uvs, uv and uvs[uv < 0 and #uvs + 1 + uv or uv] or { 0, 0 })
      end

      table.insert(groups[#groups].faces, faces.new(face_points, face_uvs))
    end
  end

  local all = {}

  for _, group in groups do
    local group_faces = group.is_billboard and to_billboard(group.faces) or group.faces
    table.move(group_faces, 1, #group_faces, #all + 1, all)
  end

  return all, image_path
end

return files
