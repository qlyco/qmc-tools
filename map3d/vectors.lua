local STRAIGHT = 0.25

local vectors = {}

function vectors.dot(a, b)
  return a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
end

function vectors.cross(a, b)
  return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
end

function vectors.add(a, b, scale)
  return { a[1] + b[1] * scale, a[2] + b[2] * scale, a[3] + b[3] * scale }
end

-- part goes from 0 to 1.
function vectors.between(a, b, part)
  local result = {}

  for i, value in a do result[i] = value + (b[i] - value) * part end

  return result
end

-- Adding 0 turns -0 into 0.
function vectors.round_to(value, size)
  return math.round(value / size) * size + 0
end

-- Rounds a movement of the mouse. When it's almost straight, it gets straight.
function vectors.snap(movement, size)
  local longest = math.max(math.abs(movement[1]), math.abs(movement[2]), math.abs(movement[3]))
  local result = {}

  for axis = 1, 3 do
    local is_small = math.abs(movement[axis]) < longest * STRAIGHT
    result[axis] = is_small and 0 or vectors.round_to(movement[axis], size)
  end

  return result
end

-- Newell's method. It also works for faces that are not flat.
-- https://www.khronos.org/opengl/wiki/Calculating_a_Surface_Normal#Newell.27s_Method
function vectors.normal(points)
  local normal = { 0, 0, 0 }

  for i, point in points do
    normal = vectors.add(normal, vectors.cross(points[i % #points + 1], point), 1)
  end

  local length = math.sqrt(vectors.dot(normal, normal))

  return length > 0.001 and vectors.add({ 0, 0, 0 }, normal, 1 / length) or nil
end

return vectors
