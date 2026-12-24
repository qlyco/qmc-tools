local undo = include("undo")

local CHAR_WIDTH = 8
local CHAR_HEIGHT = 12
local COLUMNS = 80
local ROWS = 28
local GUTTER = 5
local TEXT_COLUMNS = COLUMNS - GUTTER
local TEXT_TOP = CHAR_HEIGHT
local STATUS_TOP = 29 * CHAR_HEIGHT
local BLINK_FRAMES = 30
local MESSAGE_FRAMES = 180
local UNDO_FRAMES = 20
local WHEEL_ROWS = 3
local INDENT = "  "

local BACKGROUND_COLOR = 0
local TEXT_COLOR = 3
local BAR_COLOR = 24
local NUMBER_LINE_COLOR = 1
local CURSOR_COLOR = 14
local KEYWORD_COLOR = 26
local STRING_COLOR = 18
local COMMENT_COLOR = 2
local NUMBER_COLOR = 10

local KEYWORDS = {}

for word in ("and break continue do else elseif end false for function if in local nil not or repeat return then true until while"):gmatch("%a+") do
  KEYWORDS[word] = true
end

local path = ""
local lines = { "" }
local row = 1
local column = 1
local top_row = 1
local left_column = 1
local is_changed = false
local is_leaving = false
local clipboard = ""
local message = ""
local message_frames = 0
local blink = 0
local is_mouse_down = false
local history = nil
local frames_until_step = nil

local function say(text_to_show)
  message = text_to_show
  message_frames = MESSAGE_FRAMES
end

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
  is_leaving = false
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
    is_leaving = false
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
  say("Line copied")
end

local function cut_line()
  clipboard = table.remove(lines, row)

  if #lines == 0 then
    lines[1] = ""
  end

  mark_changed()
  say("Line cut")
end

local function paste_line()
  table.insert(lines, row, clipboard)
  row += 1
  mark_changed()
end

local function save()
  local is_ok, problem = pcall(store, path, table.concat(lines, "\n") .. "\n")

  if is_ok then
    is_changed = false
    say("Saved")
  else
    say((tostring(problem):gsub("^[^:]*:%d+: ", "")))
  end
end

local function leave()
  if is_changed and not is_leaving then
    is_leaving = true
    say("Not saved! Esc again to leave")
    return
  end

  exit()
end

local function load_file()
  if fstat(path) == nil then
    say("New file")
    return
  end

  local content = fetch(path):gsub("\r\n", "\n"):gsub("\t", INDENT):gsub("\n$", "")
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
  local x = (GUTTER - left_column + 1) * CHAR_WIDTH

  if not path:lower():match("%.lua$") then
    text(line, x, y, TEXT_COLOR)
    return
  end

  for _, part in split_into_colored_parts(line) do
    text(part.text, x, y, part.color)
    x += character_count(part.text) * CHAR_WIDTH
  end
end

local function handle_control_keys()
  if keyp("s") then save() end
  if keyp("x") then cut_line() end
  if keyp("v") then paste_line() end
  if keyp("z") then change_history(undo.back) end
  if keyp("y") then change_history(undo.forward) end
end

local function handle_keys()
  if keyp("up") then row -= 1 end
  if keyp("down") then row += 1 end
  if keyp("pageup") then row -= ROWS end
  if keyp("pagedown") then row += ROWS end

  clamp_cursor()

  if keyp("left") then move_left() end
  if keyp("right") then move_right() end
  if keyp("home") then column = 1 end
  if keyp("end") then column = character_count(lines[row]) + 1 end
  if keyp("backspace") then delete_before() end
  if keyp("delete") then delete_after() end
end

local function handle_mouse()
  local x, y, buttons, wheel = mouse()

  if wheel ~= 0 then
    row -= wheel * WHEEL_ROWS
    clamp_cursor()
  end

  if buttons == 1 and not is_mouse_down and y >= TEXT_TOP and y < STATUS_TOP then
    row = top_row + (y - TEXT_TOP) // CHAR_HEIGHT
    column = x // CHAR_WIDTH - GUTTER + left_column
    clamp_cursor()
    blink = 0
  end

  is_mouse_down = buttons == 1
end

function _break()
  copy_line()
end

if #args < 1 then
  print("usage: edit <file>")
  exit(1)
end

path = fullpath(args[1])

if fstat(path) == "folder" then
  print(path .. ": is a folder")
  exit(1)
end

load_file()
history = undo.new({ lines = table.clone(lines), row = 1, column = 1 })

function _update()
  local old_row, old_column = row, column
  local typed = readtext()

  if keyp("escape") then
    leave()
  end

  if key("ctrl") then
    handle_control_keys()
  end

  handle_keys()

  if typed ~= "" and not key("ctrl") then
    insert_text(typed)
  end

  if keyp("tab") then insert_text(INDENT) end
  if keyp("enter") then break_line() end

  handle_mouse()
  clamp_cursor()
  follow_cursor()

  -- Typing without a break is one step.
  if frames_until_step then
    frames_until_step -= 1
    if frames_until_step == 0 or row ~= old_row then add_undo_step() end
  end

  blink = (row ~= old_row or column ~= old_column) and 0 or blink + 1
  message_frames = math.max(0, message_frames - 1)
end

function _draw()
  clear(BACKGROUND_COLOR)
  clip(GUTTER * CHAR_WIDTH, TEXT_TOP, TEXT_COLUMNS * CHAR_WIDTH, ROWS * CHAR_HEIGHT)

  for i = 0, ROWS - 1 do
    if lines[top_row + i] then
      draw_line(lines[top_row + i], TEXT_TOP + i * CHAR_HEIGHT)
    end
  end

  clip()

  for i = 0, ROWS - 1 do
    if lines[top_row + i] then
      local number = string.format("%4d", top_row + i)
      text(number, 0, TEXT_TOP + i * CHAR_HEIGHT, top_row + i == row and COMMENT_COLOR or NUMBER_LINE_COLOR)
    end
  end

  if blink % (BLINK_FRAMES * 2) < BLINK_FRAMES then
    local x = (GUTTER + column - left_column) * CHAR_WIDTH
    fillrect(x, TEXT_TOP + (row - top_row) * CHAR_HEIGHT, 2, CHAR_HEIGHT, CURSOR_COLOR)
  end

  fillrect(0, 0, 640, CHAR_HEIGHT, BAR_COLOR)
  text(path .. (is_changed and " *" or ""), CHAR_WIDTH, 0, TEXT_COLOR)
  text(string.format("%d:%d", row, column), 560, 0, TEXT_COLOR)
  fillrect(0, STATUS_TOP, 640, CHAR_HEIGHT, BAR_COLOR)

  local help = "Ctrl+  S save  Z undo  Y redo  C copy line  X cut line  V paste line    Esc leave"
  text(message_frames > 0 and message or help, CHAR_WIDTH, STATUS_TOP, TEXT_COLOR)
end
