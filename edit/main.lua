local ui = include("libui")
local uiplus = include("libuiplus")
local undo = include("libundo")

local CHAR_WIDTH = 8
local CHAR_HEIGHT = 12
local ROWS = 18
local TEXT_LEFT = 28
local TEXT_TOP = 22
local TEXT_COLUMNS = 36
local ICON_SIZE = 18
local PLAY_LEFT = 280
local SAVE_LEFT = 300
local POSITION_RIGHT = 274
local BLINK_FRAMES = 30
local UNDO_FRAMES = 20
local WHEEL_ROWS = 3
local INDENT = "  "

local BACKGROUND_COLOR = 0
local TEXT_COLOR = 3
local NUMBER_LINE_COLOR = 1
local CURSOR_COLOR = 14
local KEYWORD_COLOR = 26
local STRING_COLOR = 18
local COMMENT_COLOR = 2
local NUMBER_COLOR = 10
local PLAY_COLOR = 1
local SAVE_COLOR = 17
local PLAY_ICON = 0
local SAVE_ICON = 1

local KEYWORDS = {}

local KEYWORD_LIST = "and break continue do else elseif end false for function if in local nil not or repeat return "
  .. "then true until while"

for word in KEYWORD_LIST:gmatch("%a+") do
  KEYWORDS[word] = true
end

local icons = loadspr(appdir() .. "/icons.bmp", ICON_SIZE - 2, ICON_SIZE - 2)
local path = args[1] and fullpath(args[1])
local lines = { "" }
local row = 1
local column = 1
local top_row = 1
local left_column = 1
local is_changed = false
local clipboard = ""
local blink = 0
local is_mouse_down = false
local history = nil
local frames_until_step = nil
local must_play = false

local function character_count(line)
  return utf8.len(line) or #line
end

local function split_at_character(line, position)
  local byte = utf8.len(line) and utf8.offset(line, position) or position
  return line:sub(1, byte - 1), line:sub(byte)
end

local function clamp_cursor()
  row = math.clamp(row, 1, #lines)
  column = math.clamp(column, 1, character_count(lines[row]) + 1)
end

local function follow_cursor()
  top_row = math.clamp(top_row, row - ROWS + 1, row)
  left_column = math.clamp(left_column, column - TEXT_COLUMNS + 1, column)
end

local function mark_changed()
  is_changed = true
  frames_until_step = UNDO_FRAMES
end

local function add_undo_step()
  if frames_until_step then
    frames_until_step = nil
    undo.add(history, { lines = table.clone(lines), row = row, column = column })
  end
end

local function change_history(direction)
  add_undo_step()

  local state = direction(history)

  if state then
    lines = table.clone(state.lines)
    row, column = state.row, state.column
    is_changed = true
  end
end

local function insert_text(new_text)
  local before, after = split_at_character(lines[row], column)
  lines[row] = before .. new_text .. after
  column += character_count(new_text)
  mark_changed()
end

local function break_line()
  local before, after = split_at_character(lines[row], column)
  local indent = before:match("^%s*")

  lines[row] = before
  table.insert(lines, row + 1, indent .. after)
  row += 1
  column = #indent + 1
  mark_changed()
end

local function join_with_previous()
  column = character_count(lines[row - 1]) + 1
  lines[row - 1] = lines[row - 1] .. table.remove(lines, row)
  row -= 1
end

local function delete_before()
  if column > 1 then
    local before, after = split_at_character(lines[row], column)
    local kept = split_at_character(before, column - 1)
    lines[row] = kept .. after
    column -= 1
    mark_changed()
  elseif row > 1 then
    join_with_previous()
    mark_changed()
  end
end

local function move_right()
  if column <= character_count(lines[row]) then
    column += 1
  elseif row < #lines then
    row += 1
    column = 1
  end
end

local function move_left()
  if column > 1 then
    column -= 1
  elseif row > 1 then
    row -= 1
    column = character_count(lines[row]) + 1
  end
end

local function delete_after()
  if column <= character_count(lines[row]) or row < #lines then
    move_right()
    delete_before()
  end
end

local function copy_line()
  clipboard = lines[row]
  ui.toast("Line copied")
end

local function cut_line()
  clipboard = table.remove(lines, row)

  if #lines == 0 then
    lines[1] = ""
  end

  mark_changed()
  ui.toast("Line cut")
end

local function paste_line()
  table.insert(lines, row, clipboard)
  row += 1
  mark_changed()
end

local function store_text(new_path)
  store(new_path, table.concat(lines, "\n") .. "\n")
  path = new_path
  is_changed = false
end

local function save(on_saved)
  uiplus.save(path, nil, store_text, on_saved)
end

local function save_as()
  uiplus.save_box(path, nil, store_text)
end

local function is_program()
  return path ~= nil and path:lower():match("%.lua$") ~= nil
end

local function save_and_play()
  save(function() must_play = true end)
end

-- What the program prints stays until Enter is pressed.
local function play()
  must_play = false
  clear()
  cursor(0, 0)
  run(path)

  local x, y = cursor()

  if x + y > 0 then
    input("\nPress Enter")
  end
end

local function leave()
  if is_changed then
    uiplus.leave_box(save)
  else
    exit()
  end
end

local function load_file()
  if path == nil or fstat(path) == nil then
    return
  end

  local content, err = fetch(path)

  if content == nil then
    error(path .. ": " .. err, 0)
  end

  content = content:gsub("\r\n", "\n"):gsub("\t", INDENT):gsub("\n$", "")
  lines = content:split("\n")
end

local function split_into_colored_parts(line)
  local parts = {}
  local position = 1

  while position <= line:len() do
    local rest = line:sub(position)
    local part = rest:match("^%-%-.*")
    local part_color = COMMENT_COLOR

    if not part then
      part = rest:match('^"[^"]*"?') or rest:match("^'[^']*'?")
      part_color = STRING_COLOR
    end

    if not part then
      part = rest:match("^[%a_][%w_]*")
      part_color = part and KEYWORDS[part] and KEYWORD_COLOR or TEXT_COLOR
    end

    if not part then
      part = rest:match("^%d[%w%.]*")
      part_color = NUMBER_COLOR
    end

    if not part then
      part = rest:match("^[^%w_\"'%-]+") or rest:sub(1, 1)
      part_color = TEXT_COLOR
    end

    table.insert(parts, { text = part, color = part_color })
    position += #part
  end

  return parts
end

local function draw_line(line, y)
  local x = TEXT_LEFT - (left_column - 1) * CHAR_WIDTH

  if not is_program() then
    text(line, x, y, TEXT_COLOR)
    return
  end

  for _, part in split_into_colored_parts(line) do
    text(part.text, x, y, part.color)
    x += character_count(part.text) * CHAR_WIDTH
  end
end

local function menu_choices()
  return {
    { "Undo", (undo.has_back(history) or frames_until_step) and function() change_history(undo.back) end, "Ctrl Z" },
    { "Redo", undo.has_forward(history) and function() change_history(undo.forward) end, "Ctrl Y" },
    {},
    { "Cut line", cut_line, "Ctrl X" },
    { "Copy line", copy_line, "Ctrl C" },
    { "Paste line", paste_line, "Ctrl V" },
    {},
    { "Save and play", is_program() and save_and_play, "Ctrl R" },
    { "Save as", save_as },
    { "Leave", leave, "Esc" },
  }
end

local function handle_keys()
  if keyp("up", true) then row -= 1 end
  if keyp("down", true) then row += 1 end
  if keyp("pageup", true) then row -= ROWS end
  if keyp("pagedown", true) then row += ROWS end

  clamp_cursor()

  if keyp("left", true) then move_left() end
  if keyp("right", true) then move_right() end
  if keyp("home") then column = 1 end
  if keyp("end") then column = character_count(lines[row]) + 1 end
  if keyp("backspace", true) then delete_before() end
  if keyp("delete", true) then delete_after() end
end

local function handle_mouse()
  local x, y, buttons, wheel = mouse()

  if wheel ~= 0 then
    row -= wheel * WHEEL_ROWS
    clamp_cursor()
  end

  if buttons == 1 and not is_mouse_down and y >= TEXT_TOP then
    row = top_row + (y - TEXT_TOP) // CHAR_HEIGHT
    column = (x - TEXT_LEFT) // CHAR_WIDTH + left_column
    clamp_cursor()
    blink = 0
  end

  is_mouse_down = buttons == 1
end

function _break()
  copy_line()
end

if path and fstat(path) == "folder" then
  print(path .. ": not a file")
  exit(1)
end

load_file()
history = undo.new({ lines = table.clone(lines), row = 1, column = 1 })

function _update()
  if ui.is_popup_open() then
    return
  end

  if must_play then
    play()
  end

  local old_row, old_column = row, column
  local typed = readtext()

  if key("ctrl") and keyp("s") then save() end

  handle_keys()

  if typed ~= "" and not key("ctrl") then
    insert_text(typed)
  end

  if keyp("tab", true) then insert_text(INDENT) end
  if keyp("enter", true) then break_line() end

  handle_mouse()
  clamp_cursor()
  follow_cursor()

  -- Typing without a break is one step.
  if frames_until_step then
    frames_until_step -= 1

    if frames_until_step == 0 or row ~= old_row then add_undo_step() end
  end

  blink = (row ~= old_row or column ~= old_column) and 0 or blink + 1
end

local function draw_top()
  local position = row .. ":" .. column

  uiplus.title_bar(path, is_changed, menu_choices())
  text(position, POSITION_RIGHT - #position * CHAR_WIDTH, 3, COMMENT_COLOR)

  if is_program() and ui.icon_button(icons, PLAY_ICON, PLAY_LEFT, 0, ICON_SIZE, ICON_SIZE, { color = PLAY_COLOR }) then
    save_and_play()
  end

  if ui.icon_button(icons, SAVE_ICON, SAVE_LEFT, 0, ICON_SIZE, ICON_SIZE, { color = SAVE_COLOR }) then
    save()
  end
end

function _draw()
  clear(BACKGROUND_COLOR)
  ui.start()
  clip(TEXT_LEFT, TEXT_TOP, TEXT_COLUMNS * CHAR_WIDTH, ROWS * CHAR_HEIGHT)

  for i = 0, ROWS - 1 do
    if lines[top_row + i] then
      draw_line(lines[top_row + i], TEXT_TOP + i * CHAR_HEIGHT)
    end
  end

  clip()

  for i = 0, ROWS - 1 do
    if lines[top_row + i] then
      local number = string.format("%3d", top_row + i)
      text(number, 1, TEXT_TOP + i * CHAR_HEIGHT, top_row + i == row and COMMENT_COLOR or NUMBER_LINE_COLOR)
    end
  end

  if blink % (BLINK_FRAMES * 2) < BLINK_FRAMES then
    local x = TEXT_LEFT + (column - left_column) * CHAR_WIDTH
    fillrect(x, TEXT_TOP + (row - top_row) * CHAR_HEIGHT, 2, CHAR_HEIGHT, CURSOR_COLOR)
  end

  draw_top()
  ui.finish()
end
