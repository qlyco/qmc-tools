local ui = include("libui")

local RATE = 11025
local MIDPOINT = 128
local JUMP_SECONDS = 5

local LEFT = 4
local TOP = 22
local WIDTH = 312
local HEIGHT = 202
local BAR_HEIGHT = 18
local ICON_SIZE = 18
local PLAY_LEFT = 300
local PLAY_ICON = 0
local PAUSE_ICON = 1
local CENTER = TOP + HEIGHT // 2
local SAMPLES_PER_COLUMN = 24

local BACKGROUND_COLOR = 24
local PANEL_COLOR = 0
local LOOP_COLOR = 25
local WAVE_COLOR = 22
local PLAY_COLOR = 14
local TEXT_COLOR = 3
local BUTTON_COLOR = 1

if #args < 1 then
  function _update()
    if keyp("escape") then exit() end
  end

  function _draw()
    clear(BACKGROUND_COLOR)
    text("No file", 132, 114, TEXT_COLOR)
  end

  return
end

local is_ok, sound = pcall(loadsound, args[1])

if not is_ok then
  print(sound)
  exit(1)
end

local icons = loadspr(appdir() .. "/icons.bmp", ICON_SIZE - 2, ICON_SIZE - 2)
local length = #sound.samples
local columns = {}
local start_position = 0
local is_playing = false
local was_playing = nil

for column = 0, WIDTH - 1 do
  local first = column * length // WIDTH + 1
  local last = math.max(first, (column + 1) * length // WIDTH)
  local low, high = MIDPOINT, MIDPOINT

  for i = first, last, math.max(1, (last - first) // SAMPLES_PER_COLUMN) do
    local sample = sound.samples:byte(i) or MIDPOINT
    low, high = math.min(low, sample), math.max(high, sample)
  end

  columns[column] = { low = low, high = high }
end

local function get_position()
  if not is_playing then
    return start_position
  end

  local position = start_position + (soundpos(0) or length)

  if sound.repeats and position >= length then
    return sound.loop_start + (position - sound.loop_start) % (length - sound.loop_start)
  end

  return math.min(position, length)
end

local function pause()
  start_position = get_position()
  is_playing = false
  stopsound(0)
end

local function play()
  start_position = start_position < length and start_position or 0
  is_playing = true

  local samples = sound.samples:sub(start_position + 1)
  local loop_start = sound.loop_start - start_position

  if sound.repeats and loop_start < 0 then
    loop_start = #samples
    samples = samples .. sound.samples:sub(sound.loop_start + 1)
  end

  playsound({ samples = samples, repeats = sound.repeats, loop_start = loop_start }, 0)
end

local function jump(position)
  local must_play = is_playing

  pause()
  start_position = math.clamp(position, 0, length)

  if must_play then play() end
end

local function jump_with_mouse()
  local x = ui.held(LEFT, TOP, WIDTH, HEIGHT)

  if x then
    was_playing = was_playing or is_playing
    pause()
    start_position = math.clamp((x - LEFT) * length // WIDTH, 0, length)
  elseif was_playing ~= nil then
    if was_playing then play() end

    was_playing = nil
  end
end

local function play_or_pause()
  if is_playing then
    pause()
  elseif length > 0 then
    play()
  end
end

if length > 0 then play() end

function _update()
  if keyp("escape") then exit() end
  if keyp("left", true) then jump(get_position() - JUMP_SECONDS * RATE) end
  if keyp("right", true) then jump(get_position() + JUMP_SECONDS * RATE) end

  if keyp("space") then play_or_pause() end

  if is_playing and get_position() == length then pause() end
end

local function to_text(position)
  local seconds = position / RATE

  return string.format("%d:%04.1f", seconds // 60, seconds % 60)
end

function _draw()
  clear(BACKGROUND_COLOR)
  ui.start()
  jump_with_mouse()

  local position = get_position()

  text(args[1]:match("[^/]*$"), LEFT, (BAR_HEIGHT - 12) // 2, TEXT_COLOR)

  local options = { color = BUTTON_COLOR, hint = is_playing and "Pause" or "Play" }

  if ui.icon_button(icons, is_playing and PAUSE_ICON or PLAY_ICON, PLAY_LEFT, 0, ICON_SIZE, ICON_SIZE, options) then
    play_or_pause()
  end

  fillrect(LEFT, TOP, WIDTH, HEIGHT, PANEL_COLOR)

  if sound.repeats then
    local loop_left = sound.loop_start * WIDTH // math.max(length, 1)
    fillrect(LEFT + loop_left, TOP, WIDTH - loop_left, HEIGHT, LOOP_COLOR)
  end

  for column, range in columns do
    local top = CENTER - (range.high - MIDPOINT) * HEIGHT / 256
    local bottom = CENTER - (range.low - MIDPOINT) * HEIGHT / 256
    line(LEFT + column, top, LEFT + column, bottom, WAVE_COLOR)
  end

  local x = LEFT + position * WIDTH // math.max(length, 1)
  line(x, TOP, x, TOP + HEIGHT - 1, PLAY_COLOR)

  ui.status(to_text(position) .. " of " .. to_text(length), "Click: jump")
  ui.finish()
end
