local CHAR_WIDTH = 8
local CHAR_HEIGHT = 12
local BYTES_PER_ROW = 16
local ROWS = 28
local TOP = CHAR_HEIGHT
local STATUS_TOP = 29 * CHAR_HEIGHT
local PLACE_LEFT = CHAR_WIDTH
local HEX_LEFT = 11 * CHAR_WIDTH
local HEX_WIDTH = 3 * CHAR_WIDTH
local TEXT_LEFT = 61 * CHAR_WIDTH
local WHEEL_ROWS = 3
local MESSAGE_FRAMES = 180
local HELP = "Tab: hex or text  Ctrl+S: save  Ctrl+Z/Y: undo  Esc: leave"

local BACKGROUND_COLOR = 0
local TEXT_COLOR = 3
local QUIET_COLOR = 2
local BAR_COLOR = 24
local CURSOR_COLOR = 25
local OTHER_CURSOR_COLOR = 1

local path = ""
local bytes = buffer.create(0)
local size = 0
local cursor_place = 0
local top_row = 0
local is_text_side = false
local is_second_digit = false
local is_changed = false
local is_leaving = false
local is_mouse_down = false
local changes = {}
local change_count = 0
local message = ""
local message_frames = 0

local function say(text_to_show)
  message = text_to_show
  message_frames = MESSAGE_FRAMES
end

local function move_to(place)
  cursor_place = math.clamp(place, 0, math.max(0, size - 1))
  is_second_digit = false
end

local function mark_changed()
  is_changed = true
  is_leaving = false
end

local function change_byte(value)
  while #changes > change_count do
    table.remove(changes)
  end

  table.insert(changes, { place = cursor_place, old = buffer.readu8(bytes, cursor_place), new = value })
  change_count += 1
  buffer.writeu8(bytes, cursor_place, value)
  mark_changed()
end

local function go_back()
  local change = changes[change_count]

  if change then
    buffer.writeu8(bytes, change.place, change.old)
    change_count -= 1
    move_to(change.place)
    mark_changed()
  end
end

local function go_forward()
  local change = changes[change_count + 1]

  if change then
    buffer.writeu8(bytes, change.place, change.new)
    change_count += 1
    move_to(change.place)
    mark_changed()
  end
end

local function type_digit(digit)
  local value = buffer.readu8(bytes, cursor_place)

  if is_second_digit then
    change_byte(value // 16 * 16 + digit)
    move_to(cursor_place + 1)
  else
    change_byte(digit * 16 + value % 16)
    is_second_digit = true
  end
end

local function type_text(typed)
  for character in typed:gmatch("[ -~]") do
    local digit = tonumber(character, 16)

    if is_text_side then
      change_byte(character:byte())
      move_to(cursor_place + 1)
    elseif digit then
      type_digit(digit)
    end
  end
end

local function save()
  local is_ok = pcall(store, path, buffer.tostring(bytes))

  if is_ok then
    is_changed = false
  end

  say(is_ok and "Saved" or "Cannot save")
end

local function leave()
  if is_changed and not is_leaving then
    is_leaving = true
    say("Not saved! Esc again to leave")
    return
  end

  exit()
end

local function handle_keys()
  if keyp("escape") then leave() end
  if keyp("left") then move_to(cursor_place - 1) end
  if keyp("right") then move_to(cursor_place + 1) end
  if keyp("up") and cursor_place >= BYTES_PER_ROW then move_to(cursor_place - BYTES_PER_ROW) end
  if keyp("down") and cursor_place + BYTES_PER_ROW < size then move_to(cursor_place + BYTES_PER_ROW) end
  if keyp("pageup") then move_to(cursor_place - ROWS * BYTES_PER_ROW) end
  if keyp("pagedown") then move_to(cursor_place + ROWS * BYTES_PER_ROW) end
  if keyp("home") then move_to(0) end
  if keyp("end") then move_to(size - 1) end

  if keyp("tab") then
    is_text_side = not is_text_side
    is_second_digit = false
  end
end

local function handle_control_keys()
  if keyp("s") then save() end
  if keyp("z") then go_back() end
  if keyp("y") then go_forward() end
end

local function click(x, y)
  local is_over_text = x >= TEXT_LEFT
  local column = is_over_text and (x - TEXT_LEFT) // CHAR_WIDTH or (x - HEX_LEFT) // HEX_WIDTH
  local row = top_row + (y - TOP) // CHAR_HEIGHT

  if column >= 0 and column < BYTES_PER_ROW and y >= TOP and y < STATUS_TOP then
    is_text_side = is_over_text
    move_to(row * BYTES_PER_ROW + column)
  end
end

local function handle_mouse()
  local x, y, buttons, wheel = mouse()

  if wheel ~= 0 then
    move_to(cursor_place - wheel * WHEEL_ROWS * BYTES_PER_ROW)
  end

  if buttons == 1 and not is_mouse_down then
    click(x, y)
  end

  is_mouse_down = buttons == 1
end

local function draw_cursor()
  local column = cursor_place % BYTES_PER_ROW
  local y = TOP + (cursor_place // BYTES_PER_ROW - top_row) * CHAR_HEIGHT
  local hex_x = HEX_LEFT + column * HEX_WIDTH
  local digit_x = hex_x + (is_second_digit and CHAR_WIDTH or 0)

  fillrect(hex_x, y, 2 * CHAR_WIDTH, CHAR_HEIGHT, OTHER_CURSOR_COLOR)
  fillrect(TEXT_LEFT + column * CHAR_WIDTH, y, CHAR_WIDTH, CHAR_HEIGHT, OTHER_CURSOR_COLOR)

  if is_text_side then
    fillrect(TEXT_LEFT + column * CHAR_WIDTH, y, CHAR_WIDTH, CHAR_HEIGHT, CURSOR_COLOR)
  else
    fillrect(digit_x, y, CHAR_WIDTH, CHAR_HEIGHT, CURSOR_COLOR)
  end
end

local function draw_row(row, y)
  local place = row * BYTES_PER_ROW
  local content = buffer.readstring(bytes, place, math.min(BYTES_PER_ROW, size - place))
  local hex = content:gsub(".", function(character)
    return string.format("%02X ", character:byte())
  end)

  text(string.format("%08X", place), PLACE_LEFT, y, QUIET_COLOR)
  text(hex, HEX_LEFT, y, TEXT_COLOR)
  text(content:gsub("[^ -~]", "."), TEXT_LEFT, y, TEXT_COLOR)
end

if #args < 1 then
  print("usage: hex <file>")
  exit(1)
end

path = fullpath(args[1])
bytes = buffer.fromstring(fetch(path))
size = buffer.len(bytes)

function _update()
  local typed = readtext()

  handle_keys()
  handle_mouse()

  if key("ctrl") then
    handle_control_keys()
  elseif size > 0 then
    type_text(typed)
  end

  local cursor_row = cursor_place // BYTES_PER_ROW

  top_row = math.clamp(top_row, cursor_row - ROWS + 1, cursor_row)
  message_frames = math.max(0, message_frames - 1)
end

function _draw()
  clear(BACKGROUND_COLOR)

  if size > 0 then
    draw_cursor()
  end

  for i = 0, ROWS - 1 do
    if (top_row + i) * BYTES_PER_ROW < size then
      draw_row(top_row + i, TOP + i * CHAR_HEIGHT)
    end
  end

  fillrect(0, 0, 640, CHAR_HEIGHT, BAR_COLOR)
  text(path .. (is_changed and " *" or ""), PLACE_LEFT, 0, TEXT_COLOR)
  text(string.format("%X of %X", cursor_place, size), TEXT_LEFT, 0, TEXT_COLOR)
  fillrect(0, STATUS_TOP, 640, CHAR_HEIGHT, BAR_COLOR)
  text(message_frames > 0 and message or HELP, PLACE_LEFT, STATUS_TOP, TEXT_COLOR)
end
