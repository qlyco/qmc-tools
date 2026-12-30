local ui = include("libui")
local uiplus = include("libuiplus")

local CHAR_WIDTH = 8
local CHAR_HEIGHT = 12
local BYTES_PER_ROW = 8
local ROWS = 17
local TOP = 21
local BOTTOM = TOP + ROWS * CHAR_HEIGHT
local OFFSET_LEFT = 2
local HEX_LEFT = 56
local HEX_WIDTH = 3 * CHAR_WIDTH
local TEXT_LEFT = 248
local ICON_SIZE = 18
local SAVE_LEFT = 300
local WHEEL_ROWS = 3

local BACKGROUND_COLOR = 0
local TEXT_COLOR = 3
local QUIET_COLOR = 1
local CHARACTER_COLOR = 23
local SAVE_COLOR = 17
local CURSOR_COLOR = 25
local OTHER_CURSOR_COLOR = 1

local icons = loadspr(appdir() .. "/icons.png", ICON_SIZE - 2, ICON_SIZE - 2)
local path = ""
local bytes = buffer.create(0)
local size = 0
local cursor_offset = 0
local top_row = 0
local is_text_side = false
local is_second_digit = false
local is_changed = false
local is_mouse_down = false
local changes = {}
local change_count = 0

local function move_to(offset)
  cursor_offset = math.clamp(offset, 0, math.max(0, size - 1))
  is_second_digit = false
end

local function mark_changed()
  is_changed = true
end

local function change_byte(value)
  while #changes > change_count do
    table.remove(changes)
  end

  table.insert(changes, { offset = cursor_offset, old = buffer.readu8(bytes, cursor_offset), new = value })
  change_count += 1
  buffer.writeu8(bytes, cursor_offset, value)
  mark_changed()
end

local function go_back()
  local change = changes[change_count]

  if change then
    buffer.writeu8(bytes, change.offset, change.old)
    change_count -= 1
    move_to(change.offset)
    mark_changed()
  end
end

local function go_forward()
  local change = changes[change_count + 1]

  if change then
    buffer.writeu8(bytes, change.offset, change.new)
    change_count += 1
    move_to(change.offset)
    mark_changed()
  end
end

local function type_digit(digit)
  local value = buffer.readu8(bytes, cursor_offset)

  if is_second_digit then
    change_byte(value // 16 * 16 + digit)
    move_to(cursor_offset + 1)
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
      move_to(cursor_offset + 1)
    elseif digit then
      type_digit(digit)
    end
  end
end

local function store_bytes(new_path)
  store(new_path, buffer.tostring(bytes))
  path = new_path
  is_changed = false
end

local function save(on_saved)
  uiplus.save(path, nil, store_bytes, on_saved)
end

local function save_as()
  uiplus.save_box(path, nil, store_bytes)
end

local function leave()
  if is_changed then
    uiplus.leave_box(save)
  else
    exit()
  end
end

local function handle_keys()
  if keyp("left", true) then move_to(cursor_offset - 1) end
  if keyp("right", true) then move_to(cursor_offset + 1) end
  if keyp("up", true) and cursor_offset >= BYTES_PER_ROW then move_to(cursor_offset - BYTES_PER_ROW) end
  if keyp("down", true) and cursor_offset + BYTES_PER_ROW < size then move_to(cursor_offset + BYTES_PER_ROW) end
  if keyp("pageup", true) then move_to(cursor_offset - ROWS * BYTES_PER_ROW) end
  if keyp("pagedown", true) then move_to(cursor_offset + ROWS * BYTES_PER_ROW) end
  if keyp("home") then move_to(0) end
  if keyp("end") then move_to(size - 1) end

  if keyp("tab") then
    is_text_side = not is_text_side
    is_second_digit = false
  end
end

local function menu_choices()
  return {
    { "Undo", change_count > 0 and go_back, "Ctrl Z" },
    { "Redo", change_count < #changes and go_forward, "Ctrl Y" },
    {},
    { "Save as", save_as },
    { "Leave", leave, "Esc" },
  }
end

local function click(x, y)
  local is_over_text = x >= TEXT_LEFT
  local column = is_over_text and (x - TEXT_LEFT) // CHAR_WIDTH or (x - HEX_LEFT) // HEX_WIDTH
  local row = top_row + (y - TOP) // CHAR_HEIGHT

  if column >= 0 and column < BYTES_PER_ROW and y >= TOP and y < BOTTOM then
    is_text_side = is_over_text
    move_to(row * BYTES_PER_ROW + column)
  end
end

local function handle_mouse()
  local x, y, buttons, wheel = mouse()

  if wheel ~= 0 then
    move_to(cursor_offset - wheel * WHEEL_ROWS * BYTES_PER_ROW)
  end

  if buttons == 1 and not is_mouse_down then
    click(x, y)
  end

  is_mouse_down = buttons == 1
end

local function draw_cursor()
  local column = cursor_offset % BYTES_PER_ROW
  local y = TOP + (cursor_offset // BYTES_PER_ROW - top_row) * CHAR_HEIGHT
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
  local offset = row * BYTES_PER_ROW
  local content = buffer.readstring(bytes, offset, math.min(BYTES_PER_ROW, size - offset))
  local hex = content:gsub(".", function(character)
    return string.format("%02X ", character:byte())
  end)

  text(string.format("%06X", offset), OFFSET_LEFT, y, QUIET_COLOR)
  text(hex, HEX_LEFT, y, TEXT_COLOR)
  text(content:gsub("[^ -~]", "."), TEXT_LEFT, y, CHARACTER_COLOR)
end

if #args < 1 then
  function _update()
    if keyp("escape") then exit() end
  end

  function _draw()
    clear(BACKGROUND_COLOR)
    text("No file", 132, 114, QUIET_COLOR)
  end

  return
end

path = fullpath(args[1])

local content, err = fetch(path)

if content == nil then
  print(path .. ": " .. err)
  exit(1)
end

bytes = buffer.fromstring(content)
size = buffer.len(bytes)

function _update()
  if ui.is_popup_open() then
    return
  end

  local typed = readtext()

  handle_keys()
  handle_mouse()

  if key("ctrl") then
    if keyp("s") then save() end
  elseif size > 0 then
    type_text(typed)
  end

  local cursor_row = cursor_offset // BYTES_PER_ROW

  top_row = math.clamp(top_row, cursor_row - ROWS + 1, cursor_row)
end

function _draw()
  clear(BACKGROUND_COLOR)
  ui.start()

  if size > 0 then
    draw_cursor()
  end

  for i = 0, ROWS - 1 do
    if (top_row + i) * BYTES_PER_ROW < size then
      draw_row(top_row + i, TOP + i * CHAR_HEIGHT)
    end
  end

  uiplus.title_bar(path, is_changed, menu_choices())

  if ui.icon_button(icons, 0, SAVE_LEFT, 0, ICON_SIZE, ICON_SIZE, { color = SAVE_COLOR, hint = "Save" }) then
    save()
  end

  ui.status(string.format("%X of %X", cursor_offset, size), is_text_side and "Tab: bytes" or "Tab: text")

  ui.finish()
end
