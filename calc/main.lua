local ui = include("libui")

local LEFT = 180
local TOP = 20
local WIDTH = 280
local DISPLAY_HEIGHT = 56
local BUTTON_WIDTH = 64
local BUTTON_HEIGHT = 42
local GAP = 8
local MAX_DIGITS = 12
local FLASH_FRAMES = 6

local BACKGROUND_COLOR = 0
local DISPLAY_COLOR = 16
local DISPLAY_TEXT_COLOR = 19
local OPERATOR_COLOR = 9
local EQUALS_COLOR = 17
local CLEAR_COLOR = 5
local HINT_COLOR = 2
local ERROR_TEXT = "Error"

local BUTTONS = {
  { "C", "±", "%", "÷" },
  { "7", "8", "9", "×" },
  { "4", "5", "6", "-" },
  { "1", "2", "3", "+" },
  { "0", ".", "<", "=" },
}

local COLORS = {
  ["C"] = CLEAR_COLOR,
  ["÷"] = OPERATOR_COLOR,
  ["×"] = OPERATOR_COLOR,
  ["-"] = OPERATOR_COLOR,
  ["+"] = OPERATOR_COLOR,
  ["="] = EQUALS_COLOR,
}

local BUTTON_FOR_KEY = { ["*"] = "×", ["x"] = "×", ["/"] = "÷", [","] = ".", ["c"] = "C" }

local OPERATIONS = {
  ["+"] = function(first, second) return first + second end,
  ["-"] = function(first, second) return first - second end,
  ["×"] = function(first, second) return first * second end,
  ["÷"] = function(first, second) return first / second end,
}

local shown = "0"
local stored = nil
local operator = nil
local next_digit_starts_number = true
local flash_label = nil
local flash_frames = 0

local function reset()
  shown = "0"
  stored = nil
  operator = nil
  next_digit_starts_number = true
end

local function show_number(number)
  local is_not_a_number = number ~= number
  local is_infinite = math.abs(number) == math.huge

  if is_not_a_number or is_infinite then
    reset()
    shown = ERROR_TEXT
    return
  end

  shown = string.format("%.10g", number)
  next_digit_starts_number = true
end

local function calculate()
  if operator and stored then
    show_number(OPERATIONS[operator](stored, tonumber(shown)))
  end
end

local function type_digit(digit)
  if next_digit_starts_number then
    shown = "0"
    next_digit_starts_number = false
  end

  if digit == "." then
    if not shown:find(".", 1, true) then
      shown = shown .. "."
    end
  elseif shown == "0" then
    shown = digit
  elseif #shown < MAX_DIGITS then
    shown = shown .. digit
  end
end

local function choose_operator(new_operator)
  local has_typed_second_number = not next_digit_starts_number

  if has_typed_second_number then
    calculate()
  end

  if shown ~= ERROR_TEXT then
    stored = tonumber(shown)
    operator = new_operator
    next_digit_starts_number = true
  end
end

local function press(label)
  flash_label = label
  flash_frames = FLASH_FRAMES

  if shown == ERROR_TEXT then
    reset()
  end

  if label:match("^[%d%.]$") then
    type_digit(label)
  elseif OPERATIONS[label] then
    choose_operator(label)
  elseif label == "=" then
    calculate()
    stored = nil
    operator = nil
    next_digit_starts_number = true
  elseif label == "C" then
    reset()
  elseif label == "±" then
    if tonumber(shown) ~= 0 then
      shown = shown:sub(1, 1) == "-" and shown:sub(2) or "-" .. shown
    end
  elseif label == "%" then
    show_number(tonumber(shown) / 100)
    next_digit_starts_number = false
  elseif label == "<" and not next_digit_starts_number then
    shown = shown:sub(1, -2)

    if shown == "" or shown == "-" then
      shown = "0"
    end
  end
end

local function is_button(label)
  for _, row in BUTTONS do
    if table.find(row, label) then
      return true
    end
  end

  return false
end

function _update()
  if keyp("escape") then exit() end
  if keyp("enter") then press("=") end
  if keyp("backspace", true) then press("<") end

  for character in readtext():gmatch(".") do
    local label = BUTTON_FOR_KEY[character] or character

    if is_button(label) then
      press(label)
    end
  end

  flash_frames = math.max(0, flash_frames - 1)
end

function _draw()
  clear(BACKGROUND_COLOR)
  ui.start()

  fillrect(LEFT, TOP, WIDTH, DISPLAY_HEIGHT, DISPLAY_COLOR)
  text(shown, LEFT + WIDTH - GAP - #shown * 16, TOP + 24, DISPLAY_TEXT_COLOR, 2)

  if operator then
    text(string.format("%.10g %s", stored, operator), LEFT + GAP, TOP + GAP, DISPLAY_TEXT_COLOR)
  end

  for row_number, row in BUTTONS do
    for column_number, label in row do
      local x = LEFT + (column_number - 1) * (BUTTON_WIDTH + GAP)
      local y = TOP + DISPLAY_HEIGHT + GAP + (row_number - 1) * (BUTTON_HEIGHT + GAP)
      local options = {
        color = COLORS[label],
        scale = 2,
        is_selected = flash_frames > 0 and flash_label == label,
      }

      if ui.button(label, x, y, BUTTON_WIDTH, BUTTON_HEIGHT, options) then
        press(label)
      end
    end
  end

  text("Click or type. Esc to leave", LEFT, 344, HINT_COLOR)
end
