-- An image with a tile for every color.
local SIZE = 8
local SHADES = 4
local COLORS = 32

local swatches = {}

function swatches.create()
  local columns, rows = COLORS // SHADES, {}

  for shade = 0, SHADES - 1 do
    local row = {}

    for column = 0, columns - 1 do table.insert(row, string.char(column * SHADES + shade):rep(SIZE)) end

    table.insert(rows, table.concat(row):rep(SIZE))
  end

  return { width = columns * SIZE, height = SHADES * SIZE, columns = 1, count = 1, pixels = table.concat(rows) }
end

return swatches
