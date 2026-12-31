local faces = include("faces.lua")
local objects = include("objects.lua")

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

function files.store(path, scene, image_path)
  local material_path = path:gsub("%.obj$", "") .. ".mtl"
  local material_name = material_path:match("[^/]*$")

  -- Other models can use the same materials.
  if fstat(material_path) and not files.is_own(material_path) then
    error(material_name .. " already exists", 0)
  end

  local points, point_numbers, uvs, uv_numbers, polygons = {}, {}, {}, {}, {}

  for _, object in scene do
    local list = faces.without_flat(object.faces)

    if #list > 0 then
      table.insert(polygons, "o " .. (object.is_billboard and BILLBOARD_PREFIX or "") .. object.name)
    end

    for _, face in list do
      local corners = {}

      for i, point in face.points do
        local uv = face.uvs[i]
        local point_line = string.format("v %.5g %.5g %.5g", point[1], point[2], -point[3])
        local uv_line = string.format("vt %.6f %.6f", uv[1], 1 - uv[2])

        corners[i] = add_once(points, point_numbers, point_line) .. "/" .. add_once(uvs, uv_numbers, uv_line)
      end

      table.insert(polygons, "f " .. table.concat(corners, " "))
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

local function read_object(name)
  local is_billboard = name:sub(1, #BILLBOARD_PREFIX) == BILLBOARD_PREFIX

  return objects.new(is_billboard and name:sub(#BILLBOARD_PREFIX + 1) or name, {}, is_billboard)
end

-- Returns the objects and the path of the image.
function files.load(path)
  ---@type any[]
  local scene = { read_object("tiles") }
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
      table.insert(scene, read_object(rest))
    elseif keyword == "mtllib" then
      image_path = find_image(folder_of(path) .. rest)
    elseif keyword == "f" then
      local face_points, face_uvs = {}, {}

      for word in rest:gmatch("%S+") do
        local point, uv = tonumber(word:match("^%-?%d+")), tonumber(word:match("^%-?%d+/(%-?%d+)"))

        table.insert(face_points, points[point < 0 and #points + 1 + point or point])
        table.insert(face_uvs, uv and uvs[uv < 0 and #uvs + 1 + uv or uv] or { 0, 0 })
      end

      table.insert(scene[#scene].faces, faces.new(face_points, face_uvs))
    end
  end

  for i = #scene, 1, -1 do
    if #scene[i].faces == 0 then table.remove(scene, i) end
  end

  return scene, image_path
end

return files
