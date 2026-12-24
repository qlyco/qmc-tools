local ui = include("libui")
local uiplus = include("libuiplus")
local undo = include("libundo")

local CHANNELS = 4
local ROWS = 32
local CELL_BYTES = 3
local PATTERN_SIZE = ROWS * CHANNELS * CELL_BYTES
local NO_NOTE = 0
local NOTE_OFF = 1
local MIDDLE_NOTE = 50
local LOWEST_NOTE = -48
local HIGHEST_NOTE = 47
local LOWEST_OCTAVE = -4
local HIGHEST_OCTAVE = 3
local NOTES_PER_OCTAVE = 12
local MIDDLE_OCTAVE = 4
local MOST_INSTRUMENTS = 255
local LONGEST_ORDER = 255
local LONGEST_TIME = 3
local SLOWEST_TEMPO = 20
local FASTEST_TEMPO = 400

local NOTE_NAMES = { "C-", "C#", "D-", "D#", "E-", "F-", "F#", "G-", "G#", "A-", "A#", "B-" }
local NOTE_KEYS = { "a", "w", "s", "e", "d", "f", "t", "g", "y", "h", "u", "j", "k" }

local PAGES = { "Pattern", "Sounds", "Song" }
local LEFT = 4
local PAGE_WIDTH = 312
local PAGE_TOP = 22
local ICON_SIZE = 18
local ICON_STEP = 24
local TOP_ICONS_LEFT = 220
local TOP_ICON_STEP = 20

local ORDER_TOP = 20
local ORDER_STEP = 31
local ORDER_WIDTH = 29
local ORDER_HEIGHT = 14
local ORDER_COLUMNS = 10
local ORDER_ROW_STEP = 20
local ORDER_ROWS = 3
local GRID_LEFT = 28
local GRID_TOP = 36
local ROW_HEIGHT = 12
local VISIBLE_ROWS = 16
local COLUMN_WIDTH = 73
local CURSOR_WIDTH = 62

local LIST_WIDTH = 150
local VISIBLE_INSTRUMENTS = 13
local LIST_ICONS_TOP = 204
local ENVELOPE_LEFT = 162
local ENVELOPE_WIDTH = 154
local ENVELOPE_HEIGHT = 70
local ENVELOPE_MARGIN = 4
local SEGMENT_WIDTH = 44
local HOLD_WIDTH = 14
local HANDLE_SIZE = 5
local HANDLE_DISTANCE = 8
local SLIDERS_TOP = 98
local SLIDER_STEP = 32

local ACTIONS_TOP = 88
local TEMPO_LEFT = 180
local TEMPO_WIDTH = 88
local VOLUMES_TOP = 124
local VOLUME_STEP = 24

local BACKGROUND_COLOR = 24
local PANEL_COLOR = 0
local BEAT_COLOR = 1
local CURSOR_COLOR = 26
local PLAY_COLOR = 17
local TEXT_COLOR = 3
local QUIET_COLOR = 2
local INSTRUMENT_COLOR = 14
local VOLUME_COLOR = 22
local LOOP_COLOR = 14
local SAVE_COLOR = 17
local RIGHT_BUTTON = 2

local WAVE_ICONS = { square = 0, triangle = 1, saw = 2, sine = 3, noise = 4 }
local NOTE_ICON = 5
local PAGE_ICONS = { Pattern = 6, Sounds = 7, Song = 8 }
local PLAY_ICON = 9
local STOP_ICON = 10
local SAVE_ICON = 11
local NEW_ICON = 12
local COPY_ICON = 13
local REPEAT_ICON = 14
local REMOVE_ICON = 15
local AGAIN_ICON = 16

local BUILT_IN_SOUNDS = { "square", "triangle", "saw", "sine", "noise", "kick", "snare", "hat" }

local ENVELOPE = { "attack", "decay", "sustain", "release" }
local FADE = { attack = 0, decay = 0.4, sustain = 0.3, release = 0.1 }
local NO_FADE = { attack = 0, decay = 0, sustain = 1, release = 0 }

local icons = loadspr(appdir() .. "/icons.bmp", 16, 16)
local path = args[1] and fullpath(args[1])
local song = {
  instruments = {}, patterns = {}, order = { 1 }, volumes = { 1, 1, 1, 1 }, tempo = 120, repeats = true, loop_start = 1,
}
local order_index = 1
local cursor_row, cursor_channel = 0, 0
local first_row = 0
local selected_instrument = 1
local shown_instrument = nil
local octave = 0
local page = "Pattern"
local held_key = nil
local dragged_handle = nil

local playing = nil
local is_playing_outdated = false
local history = nil
local needs_undo_step = false
local is_changed = false

local function mark_changed()
  is_changed = true
  is_playing_outdated = true
  needs_undo_step = true
end

local function get_pattern()
  return song.patterns[song.order[order_index]]
end

local function cell_start(row, channel)
  return (row * CHANNELS + channel) * CELL_BYTES
end

local function read_cell(row, channel)
  local start = cell_start(row, channel)
  local pattern = get_pattern()

  return buffer.readu8(pattern, start), buffer.readu8(pattern, start + 1), buffer.readu8(pattern, start + 2)
end

local function write_cell(row, channel, note, instrument, volume)
  local start = cell_start(row, channel)
  local pattern = get_pattern()

  buffer.writeu8(pattern, start, note)
  buffer.writeu8(pattern, start + 1, instrument)
  buffer.writeu8(pattern, start + 2, volume)
  mark_changed()
end

local function change_instrument_numbers(pattern, numbers)
  for start = 0, PATTERN_SIZE - 1, CELL_BYTES do
    local number = buffer.readu8(pattern, start + 1)
    buffer.writeu8(pattern, start + 1, numbers[number] or 0)
  end
end

local function find_used_instruments()
  local is_used = {}

  for _, pattern in song.patterns do
    for start = 0, PATTERN_SIZE - 1, CELL_BYTES do
      is_used[buffer.readu8(pattern, start + 1)] = true
    end
  end

  return is_used
end

local function patterns_to_strings()
  local strings = {}

  for i, pattern in song.patterns do
    strings[i] = buffer.tostring(pattern)
  end

  return strings
end

local function get_default_envelope(instrument)
  return instrument.repeats and FADE or NO_FADE
end

local function has_default_envelope(instrument)
  for name, value in get_default_envelope(instrument) do
    if instrument[name] ~= value then
      return false
    end
  end

  return true
end

-- A song only has the instruments that it uses, the changed ones and the copies.
local function to_playable_song(order, loop_start)
  local is_used = find_used_instruments()
  local instruments, numbers, patterns = {}, {}, {}

  for i, instrument in song.instruments do
    local is_changed_original = instrument.samples and not has_default_envelope(instrument)

    if instrument.is_copy or is_used[i] or is_changed_original then
      table.insert(instruments, instrument)
      numbers[i] = #instruments
    end
  end

  for i, pattern in song.patterns do
    local saved_pattern = buffer.fromstring(buffer.tostring(pattern))

    change_instrument_numbers(saved_pattern, numbers)
    patterns[i] = buffer.tostring(saved_pattern)
  end

  return {
    instruments = instruments,
    patterns = patterns,
    order = order,
    volumes = song.volumes,
    tempo = song.tempo,
    repeats = song.repeats,
    loop_start = loop_start,
  }
end

local function stop()
  stopsong()
  playing = nil
end

local function play_song()
  playsong(to_playable_song(song.order, song.loop_start), order_index)
  playing = "song"
  is_playing_outdated = false
end

local function play_pattern()
  playsong(to_playable_song({ song.order[order_index] }))
  playing = "pattern"
  is_playing_outdated = false
end

-- Changes are heard from the next start of the pattern.
local function follow_song()
  local playing_index, row = songposition()

  if playing_index == nil or row == nil then
    playing = nil
    return
  end

  if playing == "song" then
    order_index = playing_index
  end

  if row < cursor_row and is_playing_outdated then
    if playing == "song" then play_song() else play_pattern() end
  end

  cursor_row = row
end

local function select_order(new_index)
  order_index = math.clamp(new_index, 1, #song.order)

  if playing == "song" then
    play_song()
  elseif playing == "pattern" then
    play_pattern()
  end
end

local function insert_order(pattern_number)
  if #song.order == LONGEST_ORDER then
    ui.toast("Song is full")
    return
  end

  table.insert(song.order, order_index + 1, pattern_number)

  if song.loop_start > order_index then
    song.loop_start += 1
  end

  mark_changed()
  select_order(order_index + 1)
end

local function add_pattern(pattern)
  if #song.patterns < LONGEST_ORDER then
    table.insert(song.patterns, pattern)
    insert_order(#song.patterns)
  end
end

local function remove_order()
  if #song.order == 1 then
    buffer.fill(get_pattern(), 0, NO_NOTE)
    mark_changed()
    return
  end

  local number = table.remove(song.order, order_index)

  if song.loop_start > order_index then
    song.loop_start -= 1
  end

  song.loop_start = math.min(song.loop_start, #song.order)

  if not table.find(song.order, number) then
    table.remove(song.patterns, number)

    for i, other in song.order do
      song.order[i] = other > number and other - 1 or other
    end
  end

  mark_changed()
  select_order(order_index)
end

local function get_folder()
  return path and path:match("^.*/") or cwd() .. "/"
end

local function find_sounds()
  local found = {}

  for _, name in BUILT_IN_SOUNDS do
    table.insert(found, { name = name, path = name, file = name })
  end

  for _, name in ls(get_folder()) do
    if name:lower():match("%.wav$") and #found < MOST_INSTRUMENTS then
      table.insert(found, { name = name, path = name, file = get_folder() .. name })
    end
  end

  return found
end

-- The samples are only loaded when they are needed, because a folder can have many WAV files.
local function load_samples(instrument)
  if instrument.samples then
    return true
  end

  local is_ok, sound = pcall(loadsound, instrument.file)

  if not is_ok then
    ui.toast("Not a WAV file")
    return false
  end

  for name, value in sound do
    instrument[name] = value
  end

  for name, value in get_default_envelope(sound) do
    instrument[name] = value
  end

  return true
end

local function is_name_used(name)
  for _, instrument in song.instruments do
    if instrument.name == name then
      return true
    end
  end

  return false
end

-- A copy of kick.wav is kick_2, and the next one is kick_3.
local function find_free_name(instrument)
  local base_name = instrument.name:gsub("%.%w+$", ""):gsub("_%d+$", "")
  local number = 2

  while is_name_used(base_name .. "_" .. number) do
    number += 1
  end

  return base_name .. "_" .. number
end

local function copy_instrument()
  local instrument = song.instruments[selected_instrument]

  if #song.instruments == MOST_INSTRUMENTS then
    ui.toast("Too many instruments")
  elseif load_samples(instrument) then
    local free_name = find_free_name(instrument)

    ui.text_box("Name, or empty for " .. free_name, "", function(name)
      local copy = table.clone(instrument)

      copy.name = name:match("%S") and name or free_name
      copy.is_copy = true
      table.insert(song.instruments, copy)
      selected_instrument = #song.instruments
      mark_changed()
    end)
  end
end

local function delete_instrument()
  if not song.instruments[selected_instrument].is_copy then
    ui.toast("Only copies can be deleted")
    return
  end

  table.remove(song.instruments, selected_instrument)

  for _, pattern in song.patterns do
    for start = 0, PATTERN_SIZE - 1, CELL_BYTES do
      local number = buffer.readu8(pattern, start + 1)

      if number == selected_instrument then
        buffer.fill(pattern, start, NO_NOTE, CELL_BYTES)
      elseif number > selected_instrument then
        buffer.writeu8(pattern, start + 1, number - 1)
      end
    end
  end

  selected_instrument = math.min(selected_instrument, #song.instruments)
  mark_changed()
end

local function move_down()
  if not playing then
    cursor_row = (cursor_row + 1) % ROWS
  end
end

local function press_note(number)
  local instrument = song.instruments[selected_instrument]

  if not load_samples(instrument) then
    return
  end

  local note = math.clamp(number - 1 + octave * NOTES_PER_OCTAVE, LOWEST_NOTE, HIGHEST_NOTE)

  playsound(instrument, cursor_channel, note)
  held_key = { key = NOTE_KEYS[number], channel = cursor_channel }

  if page ~= "Pattern" then
    return
  end

  write_cell(cursor_row, cursor_channel, note + MIDDLE_NOTE, selected_instrument, 0)
  move_down()
end

local function set_volume(digit)
  local note, instrument = read_cell(cursor_row, cursor_channel)

  if note > NOTE_OFF then
    write_cell(cursor_row, cursor_channel, note, instrument, digit + 1)
    move_down()
  end
end

local function clone_all(tables)
  local copies = {}

  for i, original in tables do
    copies[i] = table.clone(original)
  end

  return copies
end

local function take_state()
  return {
    instruments = clone_all(song.instruments),
    patterns = patterns_to_strings(),
    order = table.clone(song.order),
    volumes = table.clone(song.volumes),
    tempo = song.tempo,
    repeats = song.repeats,
    loop_start = song.loop_start,
    order_index = order_index,
  }
end

local function use_song(state)
  song.instruments, song.volumes = clone_all(state.instruments), table.clone(state.volumes)
  song.order, song.patterns = table.clone(state.order), {}
  song.tempo, song.repeats, song.loop_start = state.tempo, state.repeats, state.loop_start

  for i, pattern in state.patterns do
    song.patterns[i] = buffer.fromstring(pattern)
  end
end

local function change_history(direction)
  local state = direction(history)

  if state then
    use_song(state)
    selected_instrument = math.min(selected_instrument, #song.instruments)
    mark_changed()
    needs_undo_step = false
    select_order(state.order_index)
  end
end

-- A song only has the names of its WAV files.
local function check_folder(folder, instruments)
  for _, instrument in instruments do
    if instrument.path:lower():match("%.wav$") and fstat(folder .. instrument.path) ~= "file" then
      error(instrument.path .. " is not in this folder", 0)
    end
  end
end

local function store_song(new_path)
  local playable_song = to_playable_song(song.order, song.loop_start)

  check_folder(new_path:match("^.*/"), playable_song.instruments)
  storesong(new_path, playable_song)
  path = new_path
  is_changed = false
end

local function save(on_saved)
  uiplus.save(path, ".qsong", store_song, on_saved)
end

local function save_as()
  uiplus.save_box(path, ".qsong", store_song)
end

local function leave()
  if is_changed then
    uiplus.leave_box(save)
  else
    exit()
  end
end

-- Returns the number of the instrument in the list.
local function add_loaded_instrument(instrument)
  for i, listed in song.instruments do
    local is_same = listed.name == instrument.name and listed.path == instrument.path

    if is_same and not listed.samples then
      song.instruments[i] = instrument
      return i
    end
  end

  if instrument.name == instrument.path then
    instrument.name = find_free_name(instrument)
  end

  instrument.is_copy = true
  table.insert(song.instruments, instrument)

  return #song.instruments
end

local function open_song()
  local loaded_song = loadsong(path)
  local numbers = {}

  for i, instrument in loaded_song.instruments do
    numbers[i] = add_loaded_instrument(instrument)
  end

  loaded_song.instruments = song.instruments
  use_song(loaded_song)

  for _, pattern in song.patterns do
    change_instrument_numbers(pattern, numbers)
  end
end

function _init()
  song.instruments = find_sounds()

  if path and fstat(path) == "file" then
    open_song()
  else
    song.patterns[1] = buffer.create(PATTERN_SIZE)
  end

  history = undo.new(take_state())
end

local function use_pattern_keys()
  if keyp("up", true) then cursor_row = (cursor_row - 1) % ROWS end
  if keyp("down", true) then cursor_row = (cursor_row + 1) % ROWS end
  if keyp("left", true) then cursor_channel = (cursor_channel - 1) % CHANNELS end
  if keyp("right", true) then cursor_channel = (cursor_channel + 1) % CHANNELS end

  if keyp("o") then
    write_cell(cursor_row, cursor_channel, NOTE_OFF, 0, 0)
    move_down()
  end

  if keyp("delete", true) or keyp("backspace", true) then
    write_cell(cursor_row, cursor_channel, NO_NOTE, 0, 0)
    move_down()
  end

  for digit = 0, 9 do
    if keyp(tostring(digit)) then set_volume(digit) end
  end
end

local function use_sound_keys()
  if keyp("up", true) then selected_instrument = math.max(selected_instrument - 1, 1) end
  if keyp("down", true) then selected_instrument = math.min(selected_instrument + 1, #song.instruments) end
end

local function use_song_keys()
  if keyp("left", true) then select_order(order_index - 1) end
  if keyp("right", true) then select_order(order_index + 1) end
end

local PAGE_KEYS = { Pattern = use_pattern_keys, Sounds = use_sound_keys, Song = use_song_keys }

local function use_keys()
  PAGE_KEYS[page]()

  if keyp("tab") then page = PAGES[table.find(PAGES, page) % #PAGES + 1] end

  for number, name in NOTE_KEYS do
    if keyp(name) then press_note(number) end
  end
end

function _update()
  if ui.is_popup_open() then
    return
  end

  if held_key and not key(held_key.key) then
    stopsound(held_key.channel)
    held_key = nil
  end

  if playing then
    follow_song()
  end

  if not key("ctrl") then
    use_keys()
  elseif keyp("s") then
    save()
  end
end

local function change_octave(step)
  octave = math.clamp(octave + step, LOWEST_OCTAVE, HIGHEST_OCTAVE)
end

local function menu_choices()
  return {
    { "Undo", undo.has_back(history) and function() change_history(undo.back) end, "Ctrl Z" },
    { "Redo", undo.has_forward(history) and function() change_history(undo.forward) end, "Ctrl Y" },
    {},
    { playing and "Stop" or "Play pattern", playing and stop or play_pattern, "Space" },
    { playing and "Stop" or "Play song", playing and stop or play_song, "Enter" },
    { "Octave down", function() change_octave(-1) end, "Z" },
    { "Octave up", function() change_octave(1) end, "X" },
    {},
    { "Save as", save_as },
    { "Leave", leave, "Esc" },
  }
end

local function icon_button(hint, icon, x, y, options)
  options = options or { color = BEAT_COLOR }
  options.hint = hint

  return ui.icon_button(icons, icon, x, y, ICON_SIZE, ICON_SIZE, options)
end

local function draw_top()
  uiplus.title_bar(path, is_changed, menu_choices())

  for i, name in PAGES do
    local x = TOP_ICONS_LEFT + (i - 1) * TOP_ICON_STEP

    if icon_button(name, PAGE_ICONS[name], x, 0, { is_selected = name == page }) then
      page = name
    end
  end

  local play_left = TOP_ICONS_LEFT + #PAGES * TOP_ICON_STEP

  if icon_button(playing and "Stop" or "Play", playing and STOP_ICON or PLAY_ICON, play_left, 0) then
    if playing then stop() elseif page == "Song" then play_song() else play_pattern() end
  end

  if icon_button("Save", SAVE_ICON, play_left + TOP_ICON_STEP, 0, { color = SAVE_COLOR }) then
    save()
  end
end

local function draw_order_button(i, x, y)
  if ui.button(tostring(song.order[i]), x, y, ORDER_WIDTH, ORDER_HEIGHT, { is_selected = i == order_index }) then
    select_order(i)
  end

  if ui.pressed(x, y, ORDER_WIDTH, ORDER_HEIGHT, RIGHT_BUTTON) then
    song.loop_start = i
    song.repeats = true
    mark_changed()
  end

  if song.repeats and i == song.loop_start then
    fillrect(x, y + ORDER_HEIGHT, ORDER_WIDTH, 2, LOOP_COLOR)
  end
end

local function draw_order(rows)
  local last_first_row = math.max((#song.order - 1) // ORDER_COLUMNS - rows + 1, 0)
  local first = math.clamp((order_index - 1) // ORDER_COLUMNS - rows // 2, 0, last_first_row) * ORDER_COLUMNS

  for i = first + 1, math.min(first + rows * ORDER_COLUMNS, #song.order) do
    local column, row = (i - first - 1) % ORDER_COLUMNS, (i - first - 1) // ORDER_COLUMNS
    draw_order_button(i, LEFT + column * ORDER_STEP, ORDER_TOP + row * ORDER_ROW_STEP)
  end
end

local function draw_order_actions()
  if icon_button("New pattern", NEW_ICON, LEFT, ACTIONS_TOP) then
    add_pattern(buffer.create(PATTERN_SIZE))
  end

  if icon_button("Copy pattern", COPY_ICON, LEFT + ICON_STEP, ACTIONS_TOP) then
    add_pattern(buffer.fromstring(buffer.tostring(get_pattern())))
  end

  if icon_button("Play pattern again", AGAIN_ICON, LEFT + 2 * ICON_STEP, ACTIONS_TOP) then
    insert_order(song.order[order_index])
  end

  if icon_button("Remove pattern", REMOVE_ICON, LEFT + 3 * ICON_STEP, ACTIONS_TOP) then
    remove_order()
  end

  local options = { is_selected = song.repeats, color = BEAT_COLOR }

  if icon_button("Repeat song", REPEAT_ICON, LEFT + 5 * ICON_STEP, ACTIONS_TOP, options) then
    song.repeats = not song.repeats
    mark_changed()
  end
end

local function draw_tempo()
  local label = tostring(song.tempo)
  local left = TEMPO_LEFT + 48
  local tempo = ui.stepper(label, song.tempo, SLOWEST_TEMPO, FASTEST_TEMPO, left, ACTIONS_TOP - 1, TEMPO_WIDTH)

  text("Tempo", TEMPO_LEFT, ACTIONS_TOP + 3, TEXT_COLOR)

  if tempo ~= song.tempo then
    song.tempo = tempo
    mark_changed()
  end
end

local function draw_channel_volumes()
  for channel = 1, CHANNELS do
    local y = VOLUMES_TOP + (channel - 1) * VOLUME_STEP
    local old_volume = math.round(song.volumes[channel] * 100)
    local new_volume = ui.slider("channel" .. channel, 90, y, 180, old_volume, 0, 100)

    text("Channel " .. channel, LEFT, y, TEXT_COLOR)
    text(string.format("%3d%%", new_volume), 284, y, QUIET_COLOR)

    if new_volume ~= old_volume then
      song.volumes[channel] = new_volume / 100
      mark_changed()
    end
  end
end

local function draw_song()
  draw_order(ORDER_ROWS)
  draw_order_actions()
  draw_tempo()
  draw_channel_volumes()
  ui.status("Pattern " .. song.order[order_index], "Right click: repeat here")
end

local function note_name(note)
  if note == NO_NOTE then
    return "..."
  elseif note == NOTE_OFF then
    return "off"
  end

  local number = note - MIDDLE_NOTE

  return NOTE_NAMES[number % NOTES_PER_OCTAVE + 1] .. MIDDLE_OCTAVE + number // NOTES_PER_OCTAVE
end

local function draw_cell(row, channel, x, y)
  local note, instrument, volume = read_cell(row, channel)

  text(note_name(note), x, y, note == NO_NOTE and QUIET_COLOR or TEXT_COLOR)

  if note > NOTE_OFF then
    text(string.format("%02d", instrument), x + 28, y, INSTRUMENT_COLOR)
    text(volume > 0 and tostring(volume - 1) or "-", x + 48, y, VOLUME_COLOR)
  end
end

local function draw_grid()
  first_row = math.clamp(first_row, cursor_row - VISIBLE_ROWS + 3, cursor_row - 2)
  first_row = math.clamp(first_row, 0, ROWS - VISIBLE_ROWS)

  local mouse_x, mouse_y = mouse()

  fillrect(LEFT, GRID_TOP, PAGE_WIDTH, VISIBLE_ROWS * ROW_HEIGHT, PANEL_COLOR)

  for row = first_row, first_row + VISIBLE_ROWS - 1 do
    local y = GRID_TOP + (row - first_row) * ROW_HEIGHT

    if playing and row == cursor_row then
      fillrect(LEFT, y, PAGE_WIDTH, ROW_HEIGHT, PLAY_COLOR)
    elseif row % 4 == 0 then
      fillrect(LEFT, y, PAGE_WIDTH, ROW_HEIGHT, BEAT_COLOR)
    end

    if row == cursor_row then
      fillrect(GRID_LEFT + cursor_channel * COLUMN_WIDTH - 3, y, CURSOR_WIDTH, ROW_HEIGHT, CURSOR_COLOR)
    end

    text(string.format("%02d", row), LEFT + 2, y, QUIET_COLOR)

    for channel = 0, CHANNELS - 1 do
      draw_cell(row, channel, GRID_LEFT + channel * COLUMN_WIDTH, y)
    end
  end

  if ui.pressed(GRID_LEFT, GRID_TOP, CHANNELS * COLUMN_WIDTH, VISIBLE_ROWS * ROW_HEIGHT) then
    cursor_channel = math.min((mouse_x - GRID_LEFT) // COLUMN_WIDTH, CHANNELS - 1)

    if not playing then
      cursor_row = first_row + (mouse_y - GRID_TOP) // ROW_HEIGHT
    end
  end
end

local function draw_pattern()
  draw_order(1)
  draw_grid()
  ui.status("Octave " .. MIDDLE_OCTAVE + octave, "A-K note  O off  0-9 volume")
end

-- The values are from 0 to 100. Short times need small steps, so the time grows faster and faster.
local function get_envelope(instrument, name)
  local part = name == "sustain" and instrument.sustain or math.sqrt(instrument[name] / LONGEST_TIME)

  return math.round(part * 100)
end

local function set_envelope(instrument, name, value)
  local part = math.clamp(value, 0, 100) / 100

  if math.round(part * 100) ~= get_envelope(instrument, name) then
    instrument[name] = name == "sustain" and part or part ^ 2 * LONGEST_TIME
    mark_changed()
  end
end

-- The corners of the curve.
local function envelope_points(instrument)
  local function part(name)
    return get_envelope(instrument, name) / 100
  end

  local top, bottom = PAGE_TOP + ENVELOPE_MARGIN, PAGE_TOP + ENVELOPE_HEIGHT - ENVELOPE_MARGIN
  local start_x = ENVELOPE_LEFT + ENVELOPE_MARGIN
  local attack_x = start_x + part("attack") * SEGMENT_WIDTH
  local decay_x = attack_x + part("decay") * SEGMENT_WIDTH
  local hold_x = decay_x + HOLD_WIDTH
  local sustain_y = bottom - part("sustain") * (bottom - top)

  return {
    { x = start_x, y = bottom },
    { x = attack_x, y = top, name = "attack" },
    { x = decay_x, y = sustain_y, name = "decay" },
    { x = hold_x, y = sustain_y },
    { x = hold_x + part("release") * SEGMENT_WIDTH, y = bottom, name = "release" },
  }
end

local function drag_envelope(instrument, points)
  local x, y = mouse()

  if ui.pressed(ENVELOPE_LEFT, PAGE_TOP, ENVELOPE_WIDTH, ENVELOPE_HEIGHT) then
    for i, point in points do
      if point.name and math.abs(point.x - x) + math.abs(point.y - y) <= HANDLE_DISTANCE then
        dragged_handle = i
      end
    end
  elseif not ui.is_mouse_down() then
    dragged_handle = nil
  end

  if dragged_handle == nil then
    return
  end

  local name = points[dragged_handle].name

  set_envelope(instrument, name, (x - points[dragged_handle - 1].x) / SEGMENT_WIDTH * 100)

  if name == "decay" then
    local bottom = PAGE_TOP + ENVELOPE_HEIGHT - ENVELOPE_MARGIN
    set_envelope(instrument, "sustain", (bottom - y) / (ENVELOPE_HEIGHT - 2 * ENVELOPE_MARGIN) * 100)
  end
end

local function draw_curve(instrument)
  local points = envelope_points(instrument)

  fillrect(ENVELOPE_LEFT, PAGE_TOP, ENVELOPE_WIDTH, ENVELOPE_HEIGHT, PANEL_COLOR)

  for i = 1, #points - 1 do
    line(points[i].x, points[i].y, points[i + 1].x, points[i + 1].y, VOLUME_COLOR)
  end

  for _, point in points do
    if point.name then
      fillrect(point.x - HANDLE_SIZE // 2, point.y - HANDLE_SIZE // 2, HANDLE_SIZE, HANDLE_SIZE, TEXT_COLOR)
    end
  end

  drag_envelope(instrument, points)
end

local function draw_envelope_sliders(instrument)
  for i, name in ENVELOPE do
    local y = SLIDERS_TOP + (i - 1) * SLIDER_STEP
    local value = get_envelope(instrument, name)
    local label = name == "sustain" and value .. "%" or string.format("%.2f s", instrument[name])

    text(name:sub(1, 1):upper() .. name:sub(2), ENVELOPE_LEFT, y, TEXT_COLOR)
    text(label, ENVELOPE_LEFT + ENVELOPE_WIDTH - #label * 8, y, QUIET_COLOR)
    set_envelope(instrument, name, ui.slider(name, ENVELOPE_LEFT, y + 14, ENVELOPE_WIDTH, value, 0, 100))
  end
end

local function draw_instrument(number, x, y)
  local instrument = song.instruments[number]

  text(string.format("%02d", number), x + 4, y + 1, INSTRUMENT_COLOR)
  drawspr(icons, WAVE_ICONS[instrument.path] or NOTE_ICON, x + 22, y - 1)
  text(instrument.name, x + 42, y + 1, TEXT_COLOR)
end

local function draw_sounds()
  selected_instrument = ui.list(
    song.instruments, selected_instrument, LEFT, PAGE_TOP, LIST_WIDTH, VISIBLE_INSTRUMENTS, draw_instrument
  )

  if icon_button("Copy sound", COPY_ICON, LEFT, LIST_ICONS_TOP) then
    copy_instrument()
  end

  if icon_button("Delete sound", REMOVE_ICON, LEFT + ICON_STEP, LIST_ICONS_TOP) then
    delete_instrument()
  end

  local instrument = song.instruments[selected_instrument]

  if instrument ~= shown_instrument then
    shown_instrument = instrument
    load_samples(instrument)
  end

  if instrument.samples then
    draw_curve(instrument)
    draw_envelope_sliders(instrument)
  end

  ui.status("Octave " .. MIDDLE_OCTAVE + octave, "A-K listen")
end

local PAGE_CONTENTS = { Pattern = draw_pattern, Sounds = draw_sounds, Song = draw_song }

function _draw()
  clear(BACKGROUND_COLOR)
  ui.start()

  draw_top()
  PAGE_CONTENTS[page]()

  if needs_undo_step and not ui.is_mouse_down() then
    needs_undo_step = false
    undo.add(history, take_state())
  end

  ui.finish()
end
