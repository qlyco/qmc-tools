local ui = include("libui")
local uiplus = include("libuiplus")
local undo = include("libundo")

local RATE = 11025
local WAVE_LENGTH = 42
local MAX_AMPLITUDE = 127
local MIDPOINT = 128
local NOTES_PER_OCTAVE = 12
local LONGEST_TIME = 3

local LEFT = 4
local ICON_SIZE = 18
local TOP_ICONS_LEFT = 200
local TOP_ICON_STEP = 20
local VIEW_TOP = 22
local VIEW_WIDTH = 312
local VIEW_HEIGHT = 62
local VIEW_CENTER = VIEW_TOP + VIEW_HEIGHT // 2
local SCROLL_TOP = 84
local SAMPLES_PER_COLUMN = 24
local SMALLEST_VIEW = 22
local ZOOM_STEP = 1.25
local EDGE_DISTANCE = 4

local CANVAS_TOP = 96
local CANVAS_WIDTH = 288
local CANVAS_HEIGHT = 128
local CANVAS_SCALE = CANVAS_WIDTH / WAVE_LENGTH
local SOURCES_LEFT = 298
local SOURCE_STEP = 22
local SLIDERS_LEFT = 92
local SLIDERS_WIDTH = 164
local SLIDERS_TOP = 95
local SLIDER_STEP = 14

local BACKGROUND_COLOR = 24
local DIM_COLOR = 1
local PANEL_COLOR = 0
local TEXT_COLOR = 3
local QUIET_COLOR = 2
local WAVE_COLOR = 22
local SELECTION_COLOR = 25
local PLAY_COLOR = 14
local LOOP_COLOR = 18
local SAVE_COLOR = 17

local PAGES = { "Wave", "Sound" }
local PAGE_ICONS = { Wave = 6, Sound = 7 }
local TRIM_ICON = 8
local REPEAT_ICON = 9
local PLAY_ICON = 10
local STOP_ICON = 11
local SAVE_ICON = 12

-- The icons of the sources are the first ones, in the same order.
local SHAPES = { "Square", "Triangle", "Saw", "Sine" }
local SOURCES = { "Square", "Triangle", "Saw", "Sine", "Noise", "Sample" }

local NOTE_NAMES = { "C-", "C#", "D-", "D#", "E-", "F-", "F#", "G-", "G#", "A-", "A#", "B-" }
local MIDDLE_OCTAVE = 4

local SLIDERS = {
  { name = "Length", unit = "seconds", low = 1, high = 100, is_only_for_waves = true },
  { name = "Base note", unit = "name", low = -48, high = 48, is_only_for_samples = true },
  { name = "Note", unit = "notes", low = -36, high = 36 },
  { name = "Slide", unit = "notes", low = -48, high = 48 },
  { name = "Slide time", unit = "seconds", high = 100 },
  { name = "Attack", unit = "seconds", high = 100 },
  { name = "Decay", unit = "seconds", high = 100 },
  { name = "Sustain", unit = "percent", high = 100 },
  { name = "Release", unit = "seconds", high = 100 },
  { name = "Volume", unit = "percent", high = 100 },
}

local icons = loadspr(appdir() .. "/icons.png", 16, 16)
local page = "Wave"
local path = args[1] and fullpath(args[1])
local source = "Square"
local wave = {}
local noise = loadsound("noise").samples
local reference_sound = loadsound("square")
local loaded_samples = ""
local has_sample = false
local repeats = false
local loop_start = 0

local wave_settings = {
  Length = 35, ["Base note"] = 0, Note = 0, Slide = 0, ["Slide time"] = 35,
  Attack = 0, Decay = 0, Sustain = 100, Release = 20, Volume = 80,
}
local sample_settings = {
  Length = 0, ["Base note"] = 0, Note = 0, Slide = 0, ["Slide time"] = 35,
  Attack = 0, Decay = 0, Sustain = 100, Release = 0, Volume = 100,
}

local result = ""
local columns = {}
local view_start, view_length = 0, 0
---@type any
local selection = nil
local pressed_x = nil
local is_base_note_changed = false
local last_x, last_y = nil, nil
local is_outdated = false
local playing_from = nil
local is_changed = false
local history = nil

local function mark_changed()
  is_outdated = true
  is_changed = true
end

local function get_settings()
  return source == "Sample" and sample_settings or wave_settings
end

-- Low values need small steps, so the time grows faster and faster.
local function to_seconds(value)
  return (value / 100) ^ 2 * LONGEST_TIME
end

local function to_sample(amplitude)
  return math.round(MIDPOINT + math.clamp(amplitude, -1, 1) * MAX_AMPLITUDE)
end

local function use_wave(samples)
  for i = 1, WAVE_LENGTH do
    wave[i] = (samples:byte(i) - MIDPOINT) / MAX_AMPLITUDE
  end
end

local function choose_shape(name)
  source = name
  use_wave(loadsound(name:lower()).samples)
end

local function wave_to_string()
  local samples = {}

  for i, amplitude in wave do
    samples[i] = string.char(to_sample(amplitude))
  end

  return table.concat(samples)
end

local function get_source_samples()
  if source == "Sample" then
    return loaded_samples
  end

  return source == "Noise" and noise or wave_to_string()
end

-- https://en.wikipedia.org/wiki/Piano_key_frequencies
local function change_pitch(samples, settings)
  if source == "Sample" and settings.Note == 0 and settings.Slide == 0 then
    return buffer.fromstring(samples)
  end

  local from = buffer.fromstring(samples)
  local length = #samples
  local is_wave = source ~= "Sample"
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

-- An ADSR envelope.
-- https://en.wikipedia.org/wiki/Envelope_(music)#ADSR
-- https://michaelkrzyzaniak.com/AudioSynthesis/2_Audio_Synthesis/3_Envelopes/5_ADSR
local function add_envelope(samples, settings)
  local attack = to_seconds(settings.Attack) * RATE
  local decay = to_seconds(settings.Decay) * RATE
  local release = to_seconds(settings.Release) * RATE
  local sustain = settings.Sustain / 100
  local volume = settings.Volume / 100
  local count = buffer.len(samples)
  local release_start = math.max(0, count - release)

  local function level_at(position)
    if position < attack then
      return position / attack
    elseif position < attack + decay then
      return 1 - (1 - sustain) * (position - attack) / decay
    end

    return sustain
  end

  for i = 0, count - 1 do
    local level = level_at(math.min(i, release_start))

    if i > release_start then
      level *= (count - i) / (count - release_start)
    end

    buffer.writeu8(samples, i, math.round(MIDPOINT + (buffer.readu8(samples, i) - MIDPOINT) * level * volume))
  end
end

local function make_columns()
  for column = 0, VIEW_WIDTH - 1 do
    local first = view_start + column * view_length // VIEW_WIDTH + 1
    local last = math.max(first, view_start + (column + 1) * view_length // VIEW_WIDTH)
    local low, high = MIDPOINT, MIDPOINT

    for i = first, last, math.max(1, (last - first) // SAMPLES_PER_COLUMN) do
      local sample = result:byte(i) or MIDPOINT
      low, high = math.min(low, sample), math.max(high, sample)
    end

    columns[column] = { low = low, high = high }
  end
end

local function show_part(start, length)
  view_length = math.clamp(length, math.min(SMALLEST_VIEW, #result), #result)
  view_start = math.clamp(start, 0, #result - view_length)
  make_columns()
end

local function get_selection()
  if selection and selection.edge ~= selection.other_edge then
    return math.min(selection.edge, selection.other_edge), math.max(selection.edge, selection.other_edge)
  end

  return nil, nil
end

local function make_result()
  local old_length = #result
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

  if #result == old_length then
    make_columns()
  else
    show_part(0, #result)
  end
end

local function take_state()
  return {
    source = source,
    wave = table.clone(wave),
    loaded_samples = loaded_samples,
    has_sample = has_sample,
    repeats = repeats,
    loop_start = loop_start,
    wave_settings = table.clone(wave_settings),
    sample_settings = table.clone(sample_settings),
  }
end

local function change_history(direction)
  local state = direction(history)

  if state then
    source, loaded_samples, has_sample, repeats = state.source, state.loaded_samples, state.has_sample, state.repeats
    loop_start = state.loop_start
    wave = table.clone(state.wave)
    wave_settings = table.clone(state.wave_settings)
    sample_settings = table.clone(state.sample_settings)
    is_changed = true
    make_result()
  end
end

local function play()
  local first, last = get_selection()
  local samples = first and result:sub(first + 1, last) or result

  playsound({ samples = samples, repeats = repeats, loop_start = first and 0 or loop_start }, 0)
  playing_from = first or 0
end

local function stop()
  stopsound()
  playing_from = nil
end

local function use_sample(samples)
  loaded_samples = samples
  loop_start = 0
  has_sample = true
  source = "Sample"
end

local function trim()
  local first, last = get_selection()

  if first then
    sample_settings["Base note"] = get_settings()["Base note"]
    use_sample(result:sub(first + 1, last))

    -- The settings are part of the samples now.
    sample_settings.Note, sample_settings.Slide = 0, 0
    sample_settings.Attack, sample_settings.Decay, sample_settings.Release = 0, 0, 0
    sample_settings.Sustain, sample_settings.Volume = 100, 100
    mark_changed()
  else
    ui.toast("Select a part first")
  end
end

-- With a selection, the sound repeats from there.
local function change_repeat()
  local first = get_selection()

  if first and source == "Sample" then
    loop_start = first * #loaded_samples // #result
    repeats = true
  else
    loop_start = 0
    repeats = not repeats
  end

  mark_changed()
end

local function store_result(new_path)
  storesound(new_path, {
    samples = result,
    repeats = repeats,
    loop_start = loop_start,
    base_note = get_settings()["Base note"],
  })
  path = new_path
  is_changed = false
end

local function save(on_saved)
  uiplus.save(path, ".wav", store_result, on_saved)
end

local function save_as()
  uiplus.save_box(path, ".wav", store_result)
end

local function open_file()
  local sound = loadsound(path)
  local is_one_cycle = sound.repeats and sound.loop_start == 0 and #sound.samples == WAVE_LENGTH

  repeats = sound.repeats

  if is_one_cycle and sound.base_note == 0 then
    source = "Drawn"
    use_wave(sound.samples)
  else
    use_sample(sound.samples)
    sample_settings["Base note"] = sound.base_note
    loop_start = sound.loop_start
  end
end

local function leave()
  if is_changed then
    uiplus.leave_box(save)
  else
    exit()
  end
end

local function move_edge(step)
  if selection then
    selection.edge = math.clamp(selection.edge + step, 0, #result)
    show_part(math.clamp(view_start, selection.edge - view_length, selection.edge), view_length)
  end
end

function _init()
  reference_sound.decay, reference_sound.sustain = 1, 0

  choose_shape(SHAPES[1])

  if path and fstat(path) == "file" then
    open_file()
  end

  make_result()
  history = undo.new(take_state())
end

function _update()
  if ui.is_popup_open() then
    return
  end

  if key("ctrl") and keyp("s") then save() end
  if keyp("tab") then page = page == "Wave" and "Sound" or "Wave" end
  if keyp("left", true) then move_edge(-1) end
  if keyp("right", true) then move_edge(1) end
end

local function menu_choices()
  return {
    { "Undo", undo.has_back(history) and function() change_history(undo.back) end, "Ctrl Z" },
    { "Redo", undo.has_forward(history) and function() change_history(undo.forward) end, "Ctrl Y" },
    {},
    { playing_from and "Stop" or "Play", playing_from and stop or play, "Space" },
    {},
    { "Save as", save_as },
    { "Leave", leave, "Esc" },
  }
end

local function top_icon(number, hint, icon, options)
  options.hint = hint

  return ui.icon_button(icons, icon, TOP_ICONS_LEFT + (number - 1) * TOP_ICON_STEP, 0, ICON_SIZE, ICON_SIZE, options)
end

local function draw_top()
  uiplus.title_bar(path, is_changed, menu_choices())

  for i, name in PAGES do
    if top_icon(i, name, PAGE_ICONS[name], { is_selected = name == page }) then
      page = name
    end
  end

  if top_icon(3, "Trim", TRIM_ICON, {}) then
    trim()
  end

  if top_icon(4, "Repeat", REPEAT_ICON, { is_selected = repeats }) then
    change_repeat()
  end

  if top_icon(5, playing_from and "Stop" or "Play", playing_from and STOP_ICON or PLAY_ICON, { color = DIM_COLOR }) then
    if playing_from then stop() else play() end
  end

  if top_icon(6, "Save", SAVE_ICON, { color = SAVE_COLOR }) then
    save()
  end
end

local function draw_status()
  local first, last = get_selection()
  local size = string.format("%.3f seconds", #result / RATE)

  if first then
    size = string.format("%d to %d, %d samples", first, last, last - first)
  end

  ui.status(size)
end

local function to_view_x(offset)
  return LEFT + (offset - view_start) / math.max(1, view_length) * VIEW_WIDTH
end

local function to_offset(x)
  local offset = view_start + (x - LEFT) / VIEW_WIDTH * view_length

  return math.clamp(math.round(offset), view_start, view_start + view_length)
end

local function draw_marker(offset, marker_color)
  local x = to_view_x(offset)
  line(x, VIEW_TOP, x, VIEW_TOP + VIEW_HEIGHT - 1, marker_color)
end

local function draw_play_line()
  if not playing_from then
    return
  end

  local position = soundpos(0)

  if position == nil then
    playing_from = nil
    return
  end

  draw_marker(playing_from + position, PLAY_COLOR)
end

local function draw_view()
  fillrect(LEFT, VIEW_TOP, VIEW_WIDTH, VIEW_HEIGHT, PANEL_COLOR)
  clip(LEFT, VIEW_TOP, VIEW_WIDTH, VIEW_HEIGHT)

  local first, last = get_selection()

  if first then
    local x = to_view_x(first)
    fillrect(x, VIEW_TOP, to_view_x(last) - x, VIEW_HEIGHT, SELECTION_COLOR)
  end

  for column, range in columns do
    local top = VIEW_CENTER - (range.high - MIDPOINT) * VIEW_HEIGHT / 256
    local bottom = VIEW_CENTER - (range.low - MIDPOINT) * VIEW_HEIGHT / 256
    line(LEFT + column, top, LEFT + column, bottom, WAVE_COLOR)
  end

  if repeats and loop_start > 0 then
    draw_marker(loop_start, LOOP_COLOR)
  end

  if selection then
    draw_marker(selection.edge, TEXT_COLOR)
  end

  draw_play_line()
  clip()
end

-- A press on an edge of the selection moves that edge.
local function start_selection(x)
  if selection and math.abs(x - to_view_x(selection.other_edge)) <= EDGE_DISTANCE then
    selection.edge, selection.other_edge = selection.other_edge, selection.edge
  elseif selection == nil or math.abs(x - to_view_x(selection.edge)) > EDGE_DISTANCE then
    selection = { edge = to_offset(x), other_edge = to_offset(x) }
  end

  pressed_x = x
end

local function select_with_mouse()
  local x = mouse()

  if ui.pressed(LEFT, VIEW_TOP, VIEW_WIDTH, VIEW_HEIGHT) then
    start_selection(x)
  elseif pressed_x and not ui.is_mouse_down() then
    pressed_x = nil

    if get_selection() == nil then
      selection = nil
    end
  elseif pressed_x and x ~= pressed_x then
    selection.edge = to_offset(x)
  end
end

-- The place under the mouse stays there.
local function zoom_with_wheel()
  local x, _, _, wheel = mouse()

  if wheel ~= 0 and ui.is_over(LEFT, VIEW_TOP, VIEW_WIDTH, VIEW_HEIGHT) then
    local part = (x - LEFT) / VIEW_WIDTH
    local offset = view_start + part * view_length
    local shortest = math.min(SMALLEST_VIEW, #result)
    local new_length = math.clamp(math.round(view_length / ZOOM_STEP ^ wheel), shortest, #result)

    show_part(math.round(offset - part * new_length), new_length)
  end
end

local function use_view()
  zoom_with_wheel()
  select_with_mouse()

  local new_start = ui.wide_scroll_bar(view_start, view_length, #result, LEFT, SCROLL_TOP, VIEW_WIDTH)

  if new_start ~= view_start then
    show_part(new_start, view_length)
  end
end

local function to_note_name(note)
  return NOTE_NAMES[note % NOTES_PER_OCTAVE + 1] .. MIDDLE_OCTAVE + note // NOTES_PER_OCTAVE
end

local function draw_sources()
  local choice = source

  for i, name in SOURCES do
    local y = CANVAS_TOP + (i - 1) * SOURCE_STEP
    local options = { is_selected = name == source, color = DIM_COLOR, hint = name }
    local is_shown = name ~= "Sample" or has_sample

    if is_shown and ui.icon_button(icons, i - 1, SOURCES_LEFT, y, ICON_SIZE, ICON_SIZE, options) then
      choice = name
    end
  end

  if choice == source then
    return
  end

  loop_start = 0

  if table.find(SHAPES, choice) then
    choose_shape(choice)
  else
    source = choice
  end

  mark_changed()
end

local function set_wave(x, y)
  local i = math.clamp((x - LEFT) // CANVAS_SCALE + 1, 1, WAVE_LENGTH)
  wave[i] = math.clamp(1 - (y - CANVAS_TOP) / (CANVAS_HEIGHT - 1) * 2, -1, 1)
end

local function draw_with_mouse()
  local x, y = ui.held(LEFT, CANVAS_TOP, CANVAS_WIDTH, CANVAS_HEIGHT)

  if x == nil or pressed_x then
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
  loop_start = 0
  mark_changed()
end

local function draw_canvas()
  local is_wave = source ~= "Noise" and source ~= "Sample"
  local wave_color = is_wave and WAVE_COLOR or DIM_COLOR
  local center = CANVAS_TOP + CANVAS_HEIGHT // 2

  fillrect(LEFT, CANVAS_TOP, CANVAS_WIDTH, CANVAS_HEIGHT, PANEL_COLOR)
  line(LEFT, center, LEFT + CANVAS_WIDTH - 1, center, DIM_COLOR)

  for i, amplitude in wave do
    local x = LEFT + (i - 1) * CANVAS_SCALE
    local y = CANVAS_TOP + (1 - amplitude) / 2 * (CANVAS_HEIGHT - 2)
    local before = CANVAS_TOP + (1 - (wave[i - 1] or amplitude)) / 2 * (CANVAS_HEIGHT - 2)

    line(x, before, x, y, wave_color)
    fillrect(x, y, CANVAS_SCALE, 2, wave_color)
  end
end

local function describe(slider, value)
  if slider.unit == "seconds" then
    return string.format("%.2f s", to_seconds(value))
  elseif slider.unit == "percent" then
    return value .. "%"
  elseif slider.unit == "name" then
    return to_note_name(value)
  end

  return (value > 0 and "+" or "") .. value
end

-- The base note does not change the samples. A square wave plays it, to compare them.
local function change_base_note(note)
  is_base_note_changed = true
  is_changed = true
  stop()
  playsound(reference_sound, 0, note)
end

-- A repeating sound has the same pitch and volume until it stops.
local function draw_slider(slider, y)
  local settings = get_settings()
  local is_base_note = slider.name == "Base note"
  local is_disabled = repeats and not is_base_note
  local old_value = settings[slider.name]
  local low = slider.low or 0
  local value = ui.slider(slider.name, SLIDERS_LEFT, y, SLIDERS_WIDTH, old_value, low, slider.high, is_disabled)
  local label = describe(slider, value)

  text(slider.name, LEFT, y, is_disabled and QUIET_COLOR or TEXT_COLOR)
  text(label, LEFT + VIEW_WIDTH - #label * 8, y, QUIET_COLOR)
  settings[slider.name] = value

  if value == old_value then
    return
  elseif is_base_note then
    change_base_note(value)
  else
    mark_changed()
  end
end

local function draw_sound()
  local row = 0

  for _, slider in SLIDERS do
    local is_hidden = source == "Sample" and slider.is_only_for_waves
      or source ~= "Sample" and slider.is_only_for_samples

    if not is_hidden then
      draw_slider(slider, SLIDERS_TOP + row * SLIDER_STEP)
      row += 1
    end
  end
end

local function draw_wave()
  draw_with_mouse()
  draw_canvas()
  draw_sources()
end

local function use_changes()
  if ui.is_mouse_down() then
    return
  end

  if is_outdated or is_base_note_changed then
    undo.add(history, take_state())
  end

  is_base_note_changed = false

  if not is_outdated then
    return
  end

  is_outdated = false

  if pcall(make_result) then
    play()
  else
    ui.toast("Too long")
  end
end

function _draw()
  clear(BACKGROUND_COLOR)
  ui.start()

  use_view()
  draw_top()
  draw_view()

  if page == "Wave" then
    draw_wave()
  else
    draw_sound()
  end

  draw_status()
  use_changes()
  ui.finish()
end
