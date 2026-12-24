local ui = include("ui.lua")
local undo = include("undo")

local RATE = 22050
local WAVE_LENGTH = 84
local LOUDEST = 127
local MIDDLE = 128
local NOTES_PER_OCTAVE = 12
local LONGEST_TIME = 3
local MESSAGE_FRAMES = 180

local LEFT = 12
local VIEW_TOP = 28
local VIEW_WIDTH = 616
local VIEW_HEIGHT = 96
local VIEW_MIDDLE = VIEW_TOP + VIEW_HEIGHT // 2
local LOOKS_PER_COLUMN = 24
local SMALLEST_SELECTION = 4

local BUTTON_TOP = 132
local BUTTON_HEIGHT = 22
local CANVAS_TOP = 186
local CANVAS_HEIGHT = 128
local CANVAS_SCALE = 2
local CANVAS_WIDTH = WAVE_LENGTH * CANVAS_SCALE
local WAVES_LEFT = 192
local SLIDERS_LEFT = 352
local SLIDERS_TOP = 164
local SLIDER_STEP = 19

local BACKGROUND_COLOR = 24
local DIM_COLOR = 1
local PANEL_COLOR = 0
local TEXT_COLOR = 3
local QUIET_COLOR = 2
local WAVE_COLOR = 22
local SELECTION_COLOR = 25
local PLAY_COLOR = 14
local SAVE_COLOR = 17

local SHAPES = { "Square", "Triangle", "Saw", "Sine" }

local SLIDERS = {
  { name = "Length", unit = "seconds", low = 1, high = 100, is_only_for_waves = true },
  { name = "Note", unit = "notes", low = -36, high = 36 },
  { name = "Slide", unit = "notes", low = -48, high = 48 },
  { name = "Slide time", unit = "seconds", high = 100 },
  { name = "Attack", unit = "seconds", high = 100 },
  { name = "Decay", unit = "seconds", high = 100 },
  { name = "Sustain", unit = "percent", high = 100 },
  { name = "Release", unit = "seconds", high = 100 },
  { name = "Volume", unit = "percent", high = 100 },
}

local path = fullpath(args[1] or "/home/sound.wav")
local source = "Square"
local wave = {}
local noise = loadsound("noise").samples
local recording = ""
local has_recording = false
local repeats = false

local wave_settings = {
  Length = 35, Note = 0, Slide = 0, ["Slide time"] = 35,
  Attack = 0, Decay = 0, Sustain = 100, Release = 20, Volume = 80,
}
local recording_settings = {
  Length = 0, Note = 0, Slide = 0, ["Slide time"] = 35,
  Attack = 0, Decay = 0, Sustain = 100, Release = 0, Volume = 100,
}

local result = ""
local columns = {}
local selection = nil
local drag_start = nil
local last_x, last_y = nil, nil
local is_outdated = false
local playing = nil
local is_changed = false
local is_leaving = false
local history = nil
local message = ""
local message_frames = 0

local function say(text_to_show)
  message = text_to_show
  message_frames = MESSAGE_FRAMES
end

local function mark_changed()
  is_outdated = true
  is_changed = true
  is_leaving = false
end

local function get_settings()
  return source == "Recording" and recording_settings or wave_settings
end

-- Low values need small steps, so the time grows faster and faster.
local function to_seconds(value)
  return (value / 100) ^ 2 * LONGEST_TIME
end

local function to_sample(height)
  return math.round(MIDDLE + math.clamp(height, -1, 1) * LOUDEST)
end

local function use_wave(samples)
  for i = 1, WAVE_LENGTH do
    wave[i] = (samples:byte(i) - MIDDLE) / LOUDEST
  end
end

local function choose_shape(name)
  source = name
  use_wave(loadsound(name:lower()).samples)
end

local function wave_to_string()
  local samples = {}

  for i, height in wave do
    samples[i] = string.char(to_sample(height))
  end

  return table.concat(samples)
end

local function get_source_samples()
  if source == "Recording" then
    return recording
  end

  return source == "Noise" and noise or wave_to_string()
end

local function change_pitch(samples, settings)
  if source == "Recording" and settings.Note == 0 and settings.Slide == 0 then
    return buffer.fromstring(samples)
  end

  local from = buffer.fromstring(samples)
  local length = #samples
  local is_wave = source ~= "Recording"
  local slide_samples = math.max(1, to_seconds(settings["Slide time"]) * RATE)
  local lowest_note = settings.Note + math.min(0, settings.Slide)
  local slowest_speed = 2 ^ (lowest_note / NOTES_PER_OCTAVE)
  local wave_seconds = to_seconds(settings.Length) + to_seconds(settings.Release)
  local count = is_wave and wave_seconds * RATE // 1 or length / slowest_speed // 1
  local changed = buffer.create(count)
  local position = 0

  for i = 0, count - 1 do
    if not is_wave and position >= length then
      count = i
      break
    end

    buffer.writeu8(changed, i, buffer.readu8(from, position % length // 1))
    position += 2 ^ ((settings.Note + settings.Slide * math.min(1, i / slide_samples)) / NOTES_PER_OCTAVE)
  end

  return buffer.fromstring(buffer.readstring(changed, 0, count))
end

local function add_envelope(samples, settings)
  local attack = to_seconds(settings.Attack) * RATE
  local decay = to_seconds(settings.Decay) * RATE
  local release = to_seconds(settings.Release) * RATE
  local sustain = settings.Sustain / 100
  local volume = settings.Volume / 100
  local count = buffer.len(samples)
  local release_start = math.max(0, count - release)

  local function level_at(place)
    if place < attack then
      return place / attack
    elseif place < attack + decay then
      return 1 - (1 - sustain) * (place - attack) / decay
    end

    return sustain
  end

  for i = 0, count - 1 do
    local level = level_at(math.min(i, release_start))

    if i > release_start then
      level *= (count - i) / (count - release_start)
    end

    buffer.writeu8(samples, i, math.round(MIDDLE + (buffer.readu8(samples, i) - MIDDLE) * level * volume))
  end
end

local function make_columns()
  for column = 0, VIEW_WIDTH - 1 do
    local first = column * #result // VIEW_WIDTH + 1
    local last = math.max(first, (column + 1) * #result // VIEW_WIDTH)
    local low, high = MIDDLE, MIDDLE

    for i = first, last, math.max(1, (last - first) // LOOKS_PER_COLUMN) do
      local sample = result:byte(i) or MIDDLE
      low, high = math.min(low, sample), math.max(high, sample)
    end

    columns[column] = { low = low, high = high }
  end
end

local function make_result()
  local samples = get_source_samples()
  local settings = get_settings()

  if repeats then
    result = samples
  else
    local changed = change_pitch(samples, settings)
    add_envelope(changed, settings)
    result = buffer.tostring(changed)
  end

  selection = nil
  make_columns()
end

local function take_state()
  return {
    source = source,
    wave = table.clone(wave),
    recording = recording,
    has_recording = has_recording,
    repeats = repeats,
    wave_settings = table.clone(wave_settings),
    recording_settings = table.clone(recording_settings),
  }
end

local function change_history(direction)
  local state = direction(history)

  if state then
    source, recording, has_recording, repeats = state.source, state.recording, state.has_recording, state.repeats
    wave = table.clone(state.wave)
    wave_settings = table.clone(state.wave_settings)
    recording_settings = table.clone(state.recording_settings)
    is_changed = true
    is_leaving = false
    make_result()
  end
end

local function play()
  local first, last = 1, #result

  if selection then
    first, last = selection.first, selection.last
  end

  playsound({ samples = result:sub(first, last), repeats = repeats }, 0)
  playing = { start = time(), first = first, length = last - first + 1 }
end

local function stop()
  stopsound()
  playing = nil
end

local function use_recording(samples)
  recording = samples
  has_recording = true
  source = "Recording"
end

local function keep_selection()
  if selection then
    use_recording(result:sub(selection.first, selection.last))

    -- The settings are part of the samples now.
    recording_settings.Note, recording_settings.Slide = 0, 0
    recording_settings.Attack, recording_settings.Decay, recording_settings.Release = 0, 0, 0
    recording_settings.Sustain, recording_settings.Volume = 100, 100
    mark_changed()
  else
    say("Select a part first")
  end
end

local function save()
  local is_ok = pcall(storesound, path, { samples = result, repeats = repeats })

  is_changed = is_changed and not is_ok
  say(is_ok and "Saved" or "Cannot save")
end

local function open_file()
  local sound = loadsound(path)
  local is_wave = sound.repeats and #sound.samples == WAVE_LENGTH

  repeats = sound.repeats

  if is_wave then
    source = "Drawn"
    use_wave(sound.samples)
  else
    use_recording(sound.samples)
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

function _init()
  choose_shape(SHAPES[1])

  if fstat(path) == "file" then
    open_file()
  end

  make_result()
  history = undo.new(take_state())
end

function _update()
  if keyp("escape") then leave() end

  if key("ctrl") then
    if keyp("s") then save() end
    if keyp("z") then change_history(undo.back) end
    if keyp("y") then change_history(undo.forward) end
  end

  if keyp("space") then
    if playing then stop() else play() end
  end

  message_frames = math.max(0, message_frames - 1)
end

local function draw_title()
  local info = string.format("%.3f seconds", #result / RATE)

  text(message_frames > 0 and message or path .. (is_changed and " *" or ""), LEFT, 10, TEXT_COLOR)
  text(info, LEFT + VIEW_WIDTH - #info * 8, 10, TEXT_COLOR)
end

local function to_view_x(sample)
  return LEFT + (sample - 1) / math.max(1, #result) * VIEW_WIDTH
end

local function draw_play_line()
  if not playing then
    return
  end

  local played = (time() - playing.start) * RATE

  if played >= playing.length and not repeats then
    playing = nil
    return
  end

  local x = to_view_x(playing.first + played % playing.length)
  line(x, VIEW_TOP, x, VIEW_TOP + VIEW_HEIGHT - 1, PLAY_COLOR)
end

local function draw_view()
  fillrect(LEFT, VIEW_TOP, VIEW_WIDTH, VIEW_HEIGHT, PANEL_COLOR)

  if selection then
    local x = to_view_x(selection.first)
    fillrect(x, VIEW_TOP, to_view_x(selection.last + 1) - x, VIEW_HEIGHT, SELECTION_COLOR)
  end

  for column, range in columns do
    local top = VIEW_MIDDLE - (range.high - MIDDLE) * VIEW_HEIGHT / 256
    local bottom = VIEW_MIDDLE - (range.low - MIDDLE) * VIEW_HEIGHT / 256
    line(LEFT + column, top, LEFT + column, bottom, WAVE_COLOR)
  end

  draw_play_line()
end

local function select_part()
  local x = mouse()

  if ui.pressed(LEFT, VIEW_TOP, VIEW_WIDTH, VIEW_HEIGHT) then
    drag_start = x
  elseif not ui.is_mouse_down() then
    drag_start = nil
  end

  if drag_start == nil then
    return
  end

  local left = math.clamp(math.min(x, drag_start) - LEFT, 0, VIEW_WIDTH)
  local right = math.clamp(math.max(x, drag_start) - LEFT, 0, VIEW_WIDTH)

  if right - left < SMALLEST_SELECTION then
    selection = nil
  else
    selection = { first = left * #result // VIEW_WIDTH + 1, last = right * #result // VIEW_WIDTH }
  end
end

local function draw_buttons()
  if ui.button(playing and "Stop" or "Play", LEFT, BUTTON_TOP, 80, BUTTON_HEIGHT) then
    if playing then stop() else play() end
  end

  if ui.button("Keep selection", LEFT + 90, BUTTON_TOP, 130, BUTTON_HEIGHT) then
    keep_selection()
  end

  if ui.button("Repeat", LEFT + 230, BUTTON_TOP, 80, BUTTON_HEIGHT, { is_selected = repeats }) then
    repeats = not repeats
    mark_changed()
  end

  if ui.button("Save", LEFT + VIEW_WIDTH - 80, BUTTON_TOP, 80, BUTTON_HEIGHT, { color = SAVE_COLOR }) then
    save()
  end
end

local function draw_wave_buttons()
  for i, name in SHAPES do
    local y = CANVAS_TOP + (i - 1) * 26

    if ui.button(name, WAVES_LEFT, y, 64, BUTTON_HEIGHT, { is_selected = source == name }) then
      choose_shape(name)
      mark_changed()
    end
  end

  if ui.button("Noise", WAVES_LEFT + 70, CANVAS_TOP, 78, BUTTON_HEIGHT, { is_selected = source == "Noise" }) then
    source = "Noise"
    mark_changed()
  end

  if has_recording then
    local options = { is_selected = source == "Recording" }

    if ui.button("Recording", WAVES_LEFT + 70, CANVAS_TOP + 26, 78, BUTTON_HEIGHT, options) then
      source = "Recording"
      mark_changed()
    end
  end
end

local function set_wave(x, y)
  local i = math.clamp((x - LEFT) // CANVAS_SCALE + 1, 1, WAVE_LENGTH)
  wave[i] = math.clamp(1 - (y - CANVAS_TOP) / (CANVAS_HEIGHT - 1) * 2, -1, 1)
end

local function draw_with_mouse()
  local x, y = ui.held(LEFT, CANVAS_TOP, CANVAS_WIDTH, CANVAS_HEIGHT)

  if x == nil or drag_start then
    last_x, last_y = nil, nil
    return
  end

  local from_x, from_y = last_x or x, last_y or y
  local steps = math.max(math.abs(x - from_x), 1)

  for step = 0, steps do
    set_wave(from_x + (x - from_x) * step / steps, from_y + (y - from_y) * step / steps)
  end

  last_x, last_y = x, y
  source = "Drawn"
  mark_changed()
end

local function draw_canvas()
  local is_wave = source ~= "Noise" and source ~= "Recording"
  local wave_color = is_wave and WAVE_COLOR or DIM_COLOR
  local middle = CANVAS_TOP + CANVAS_HEIGHT // 2

  text("Draw a wave", LEFT, CANVAS_TOP - 16, TEXT_COLOR)
  fillrect(LEFT, CANVAS_TOP, CANVAS_WIDTH, CANVAS_HEIGHT, PANEL_COLOR)
  line(LEFT, middle, LEFT + CANVAS_WIDTH - 1, middle, DIM_COLOR)

  for i, height in wave do
    local x = LEFT + (i - 1) * CANVAS_SCALE
    local y = CANVAS_TOP + (1 - height) / 2 * (CANVAS_HEIGHT - 2)
    local before = CANVAS_TOP + (1 - (wave[i - 1] or height)) / 2 * (CANVAS_HEIGHT - 2)

    line(x, before, x, y, wave_color)
    fillrect(x, y, CANVAS_SCALE, 2, wave_color)
  end
end

local function describe(slider, value)
  if slider.unit == "seconds" then
    return string.format("%.2f s", to_seconds(value))
  elseif slider.unit == "percent" then
    return value .. "%"
  end

  return (value > 0 and "+" or "") .. value
end

local function draw_sliders()
  if repeats then
    text("A repeating sound has the same", SLIDERS_LEFT, SLIDERS_TOP + 16, QUIET_COLOR)
    text("pitch and volume until it stops.", SLIDERS_LEFT, SLIDERS_TOP + 32, QUIET_COLOR)
    return
  end

  local settings = get_settings()

  for i, slider in SLIDERS do
    if not (slider.is_only_for_waves and source == "Recording") then
      local y = SLIDERS_TOP + (i - 1) * SLIDER_STEP
      local old_value = settings[slider.name]
      local value = ui.slider(slider.name, SLIDERS_LEFT + 88, y, 130, old_value, slider.low or 0, slider.high)

      text(slider.name, SLIDERS_LEFT, y + 2, TEXT_COLOR)
      text(describe(slider, value), SLIDERS_LEFT + 226, y + 2, TEXT_COLOR)

      if value ~= old_value then
        settings[slider.name] = value
        mark_changed()
      end
    end
  end
end

function _draw()
  clear(BACKGROUND_COLOR)
  ui.start()

  select_part()
  draw_title()
  draw_view()
  draw_buttons()
  draw_with_mouse()
  draw_canvas()
  draw_wave_buttons()
  draw_sliders()

  text("Space: play   Drag over the sound: select   Ctrl+S: save   Ctrl+Z/Y: undo", LEFT, 342, TEXT_COLOR)

  if is_outdated and not ui.is_mouse_down() then
    is_outdated = false
    undo.add(history, take_state())

    if pcall(make_result) then
      play()
    else
      say("Too long")
    end
  end
end
