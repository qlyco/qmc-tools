local ui = include("ui.lua")
local undo = include("undo")

local CHANNELS = 4
local ROWS = 32
local CELL_BYTES = 3
local PATTERN_SIZE = ROWS * CHANNELS * CELL_BYTES
local NO_NOTE = 0
local NOTE_OFF = 1
local MIDDLE_NOTE = 50
local LOWEST_NOTE = -48
local HIGHEST_NOTE = 47
local NOTES_PER_OCTAVE = 12
local MIDDLE_OCTAVE = 4
local MOST_INSTRUMENTS = 12
local MOST_PLACES = 255
local LONGEST_TIME = 3
local MESSAGE_FRAMES = 180

local NOTE_NAMES = { "C-", "C#", "D-", "D#", "E-", "F-", "F#", "G-", "G#", "A-", "A#", "B-" }
local NOTE_KEYS = { "a", "w", "s", "e", "d", "f", "t", "g", "y", "h", "u", "j", "k" }

local LEFT = 8
local GRID_LEFT = 36
local GRID_TOP = 94
local ROW_HEIGHT = 12
local VISIBLE_ROWS = 22
local COLUMN_WIDTH = 82
local ORDER_TOP = 48
local ORDER_WIDTH = 24
local VISIBLE_PLACES = 13
local PANEL_LEFT = 376
local PANEL_WIDTH = 256
local LIST_TOP = 92
local LIST_STEP = 13
local VISIBLE_FILES = 18
local BUTTON_HEIGHT = 20
local SLIDER_STEP = 16

local BACKGROUND_COLOR = 24
local PANEL_COLOR = 0
local BEAT_COLOR = 1
local CURSOR_COLOR = 26
local PLAY_COLOR = 17
local TEXT_COLOR = 3
local QUIET_COLOR = 2
local INSTRUMENT_COLOR = 14
local VOLUME_COLOR = 22
local SAVE_COLOR = 17

local NEW_INSTRUMENTS = {
  { path = "square", attack = 0, decay = 0.4, sustain = 0.3, release = 0.1 },
  { path = "triangle", attack = 0, decay = 0.5, sustain = 0.5, release = 0.1 },
  { path = "saw", attack = 0, decay = 0.15, sustain = 0, release = 0.1 },
  { path = "kick", attack = 0, decay = 0, sustain = 1, release = 0 },
  { path = "snare", attack = 0, decay = 0, sustain = 1, release = 0 },
  { path = "hat", attack = 0, decay = 0, sustain = 1, release = 0 },
}

local BUILT_IN_SOUNDS = { "square", "triangle", "saw", "sine", "noise", "kick", "snare", "hat" }

local ENVELOPE = { "attack", "decay", "sustain", "release" }

local path = fullpath(args[1] or "/home/new.qsong")
local folder = path:match("^(.*)/")
local song = { instruments = {}, patterns = {}, order = { 1 }, volumes = { 1, 1, 1, 1 }, tempo = 120, repeats = true }
local place = 1
local cursor_row, cursor_channel = 0, 0
local first_row = 0
local selected_instrument = 1
local octave = 0
local held_key = nil
local files = nil
local first_file = 1

local playing = nil
local is_playing_outdated = false
local history = nil
local needs_undo_step = false
local is_changed = false
local is_leaving = false
local message = ""
local message_frames = 0

local function say(text_to_show)
  message = text_to_show
  message_frames = MESSAGE_FRAMES
end

local function mark_changed()
  is_changed = true
  is_leaving = false
  is_playing_outdated = true
  needs_undo_step = true
end

local function get_pattern()
  return song.patterns[song.order[place]]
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

-- The editor needs patterns that can change, but songs have strings.
local function to_playable_song(order)
  local patterns = {}

  for i, pattern in song.patterns do
    patterns[i] = buffer.tostring(pattern)
  end

  return {
    instruments = song.instruments,
    patterns = patterns,
    order = order,
    volumes = song.volumes,
    tempo = song.tempo,
    repeats = song.repeats,
  }
end

local function stop()
  stopsong()
  playing = nil
end

local function play_song()
  playsong(to_playable_song(song.order), place)
  playing = "song"
  is_playing_outdated = false
end

local function play_pattern()
  playsong(to_playable_song({ song.order[place] }))
  playing = "pattern"
  is_playing_outdated = false
end

-- Changes are heard from the next start of the pattern.
local function follow_song()
  local playing_place, row = songposition()

  if playing_place == nil or row == nil then
    playing = nil
    return
  end

  if playing == "song" then
    place = playing_place
  end

  if row < cursor_row and is_playing_outdated then
    if playing == "song" then play_song() else play_pattern() end
  end

  cursor_row = row
end

local function select_place(new_place)
  place = math.clamp(new_place, 1, #song.order)

  if playing == "song" then
    play_song()
  elseif playing == "pattern" then
    play_pattern()
  end
end

local function insert_place(pattern_number)
  if #song.order == MOST_PLACES then
    say("Song is full")
    return
  end

  table.insert(song.order, place + 1, pattern_number)
  mark_changed()
  select_place(place + 1)
end

local function add_pattern(pattern)
  if #song.patterns < MOST_PLACES then
    table.insert(song.patterns, pattern)
    insert_place(#song.patterns)
  end
end

local function remove_place()
  if #song.order == 1 then
    buffer.fill(get_pattern(), 0, NO_NOTE)
    mark_changed()
    return
  end

  local number = table.remove(song.order, place)

  if not table.find(song.order, number) then
    table.remove(song.patterns, number)

    for i, other in song.order do
      song.order[i] = other > number and other - 1 or other
    end
  end

  mark_changed()
  select_place(place)
end

local function add_instrument(file)
  local sound = loadsound(file.path)

  sound.path = file.name
  sound.attack = 0
  sound.decay = sound.repeats and 0.4 or 0
  sound.sustain = sound.repeats and 0.3 or 1
  sound.release = sound.repeats and 0.1 or 0
  table.insert(song.instruments, sound)
  selected_instrument = #song.instruments
  mark_changed()
end

local function remove_instrument()
  if #song.instruments == 0 then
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

  selected_instrument = math.max(1, math.min(selected_instrument, #song.instruments))
  mark_changed()
end

local function find_files()
  local found = {}

  for _, name in BUILT_IN_SOUNDS do
    table.insert(found, { name = name, path = name })
  end

  for _, name in ls(folder) do
    if name:lower():match("%.wav$") then
      table.insert(found, { name = name, path = folder .. "/" .. name })
    end
  end

  return found
end

local function move_down()
  if not playing then
    cursor_row = (cursor_row + 1) % ROWS
  end
end

local function press_note(number)
  local instrument = song.instruments[selected_instrument]

  if instrument == nil then
    say("Add an instrument first")
    return
  end

  local note = math.clamp(number - 1 + octave * NOTES_PER_OCTAVE, LOWEST_NOTE, HIGHEST_NOTE)

  playsound(instrument, cursor_channel, note)
  held_key = { key = NOTE_KEYS[number], channel = cursor_channel }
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
  local state = to_playable_song(table.clone(song.order))

  state.instruments = clone_all(song.instruments)
  state.volumes = table.clone(song.volumes)
  state.place = place

  return state
end

local function use_song(state)
  song.instruments, song.volumes = clone_all(state.instruments), table.clone(state.volumes)
  song.order, song.patterns = table.clone(state.order), {}
  song.tempo, song.repeats = state.tempo, state.repeats

  for i, pattern in state.patterns do
    song.patterns[i] = buffer.fromstring(pattern)
  end
end

local function change_history(direction)
  local state = direction(history)

  if state then
    use_song(state)
    selected_instrument = math.clamp(selected_instrument, 1, math.max(1, #song.instruments))
    mark_changed()
    needs_undo_step = false
    select_place(state.place)
  end
end

local function save()
  local is_ok = pcall(storesong, path, to_playable_song(song.order))

  is_changed = is_changed and not is_ok
  say(is_ok and "Saved" or "Cannot save")
end

local function leave()
  if files then
    files = nil
  elseif is_changed and not is_leaving then
    is_leaving = true
    say("Not saved! Esc again to leave")
  else
    exit()
  end
end

local function make_new_song()
  song.patterns[1] = buffer.create(PATTERN_SIZE)

  for i, new_instrument in NEW_INSTRUMENTS do
    local sound = loadsound(new_instrument.path)

    for name, value in new_instrument do
      sound[name] = value
    end

    song.instruments[i] = sound
  end
end

function _init()
  if fstat(path) == "file" then
    use_song(loadsong(path))
  else
    make_new_song()
  end

  history = undo.new(take_state())
end

local function use_keys()
  if keyp("up") then cursor_row = (cursor_row - 1) % ROWS end
  if keyp("down") then cursor_row = (cursor_row + 1) % ROWS end
  if keyp("left") then cursor_channel = (cursor_channel - 1) % CHANNELS end
  if keyp("right") then cursor_channel = (cursor_channel + 1) % CHANNELS end
  if keyp("z") then octave = math.max(octave - 1, -4) end
  if keyp("x") then octave = math.min(octave + 1, 3) end

  if keyp("space") then
    if playing then stop() else play_pattern() end
  end

  if keyp("enter") then
    if playing then stop() else play_song() end
  end

  if keyp("o") then
    write_cell(cursor_row, cursor_channel, NOTE_OFF, 0, 0)
    move_down()
  end

  if keyp("delete") or keyp("backspace") then
    write_cell(cursor_row, cursor_channel, NO_NOTE, 0, 0)
    move_down()
  end

  for number, name in NOTE_KEYS do
    if keyp(name) then press_note(number) end
  end

  for digit = 0, 9 do
    if keyp(tostring(digit)) then set_volume(digit) end
  end
end

function _update()
  message_frames = math.max(0, message_frames - 1)

  if held_key and not key(held_key.key) then
    stopsound(held_key.channel)
    held_key = nil
  end

  if keyp("escape") then leave() end

  if playing then
    follow_song()
  end

  if key("ctrl") then
    if keyp("s") then save() end
    if keyp("z") then change_history(undo.back) end
    if keyp("y") then change_history(undo.forward) end
  else
    use_keys()
  end
end

local function draw_top()
  text(message_frames > 0 and message or path .. (is_changed and " *" or ""), LEFT, 6, TEXT_COLOR)

  if ui.button(playing == "song" and "Stop" or "Play song", LEFT, 22, 84, BUTTON_HEIGHT) then
    if playing == "song" then stop() else play_song() end
  end

  if ui.button(playing == "pattern" and "Stop" or "Play pattern", 98, 22, 108, BUTTON_HEIGHT) then
    if playing == "pattern" then stop() else play_pattern() end
  end

  if ui.button("Repeat", 212, 22, 60, BUTTON_HEIGHT, { is_selected = song.repeats }) then
    song.repeats = not song.repeats
    mark_changed()
  end

  local tempo = ui.slider("tempo", 344, 24, 150, song.tempo, 40, 240)

  text("Tempo", 296, 26, TEXT_COLOR)
  text(tostring(tempo), 502, 26, TEXT_COLOR)

  if tempo ~= song.tempo then
    song.tempo = tempo
    mark_changed()
  end

  if ui.button("Save", 552, 22, 80, BUTTON_HEIGHT, { color = SAVE_COLOR }) then
    save()
  end
end

local function draw_order()
  local first = math.clamp(place - VISIBLE_PLACES // 2, 1, math.max(1, #song.order - VISIBLE_PLACES + 1))

  for i = first, math.min(first + VISIBLE_PLACES - 1, #song.order) do
    local x = LEFT + (i - first) * (ORDER_WIDTH + 3)

    if ui.button(tostring(song.order[i]), x, ORDER_TOP, ORDER_WIDTH, BUTTON_HEIGHT, { is_selected = i == place }) then
      select_place(i)
    end
  end

  if ui.button("New", PANEL_LEFT, ORDER_TOP, 58, BUTTON_HEIGHT) then
    add_pattern(buffer.create(PATTERN_SIZE))
  end

  if ui.button("Copy", PANEL_LEFT + 64, ORDER_TOP, 58, BUTTON_HEIGHT) then
    add_pattern(buffer.fromstring(buffer.tostring(get_pattern())))
  end

  if ui.button("Again", PANEL_LEFT + 128, ORDER_TOP, 58, BUTTON_HEIGHT) then
    insert_place(song.order[place])
  end

  if ui.button("Remove", PANEL_LEFT + 192, ORDER_TOP, 64, BUTTON_HEIGHT) then
    remove_place()
  end
end

local function draw_channel_volumes()
  for channel = 0, CHANNELS - 1 do
    local x = GRID_LEFT + channel * COLUMN_WIDTH
    local old_volume = math.round(song.volumes[channel + 1] * 100)
    local new_volume = ui.slider("channel" .. channel, x, 74, COLUMN_WIDTH - 12, old_volume, 0, 100)

    if new_volume ~= old_volume then
      song.volumes[channel + 1] = new_volume / 100
      mark_changed()
    end
  end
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
    text(string.format("%02d", instrument), x + 32, y, INSTRUMENT_COLOR)
    text(volume > 0 and tostring(volume - 1) or "-", x + 56, y, VOLUME_COLOR)
  end
end

local function draw_grid()
  first_row = math.clamp(first_row, cursor_row - VISIBLE_ROWS + 3, cursor_row - 2)
  first_row = math.clamp(first_row, 0, ROWS - VISIBLE_ROWS)

  local grid_width = GRID_LEFT - LEFT + CHANNELS * COLUMN_WIDTH
  local mouse_x, mouse_y = mouse()

  fillrect(LEFT, GRID_TOP, grid_width, VISIBLE_ROWS * ROW_HEIGHT, PANEL_COLOR)

  for row = first_row, first_row + VISIBLE_ROWS - 1 do
    local y = GRID_TOP + (row - first_row) * ROW_HEIGHT

    if playing and row == cursor_row then
      fillrect(LEFT, y, grid_width, ROW_HEIGHT, PLAY_COLOR)
    elseif row % 4 == 0 then
      fillrect(LEFT, y, grid_width, ROW_HEIGHT, BEAT_COLOR)
    end

    if row == cursor_row then
      fillrect(GRID_LEFT + cursor_channel * COLUMN_WIDTH - 4, y, COLUMN_WIDTH - 8, ROW_HEIGHT, CURSOR_COLOR)
    end

    text(string.format("%02d", row), LEFT + 4, y, QUIET_COLOR)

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

local function list_row(label, i, is_selected)
  local y = LIST_TOP + (i - 1) * LIST_STEP

  if is_selected then
    fillrect(PANEL_LEFT, y - 1, PANEL_WIDTH, LIST_STEP, CURSOR_COLOR)
  end

  text(label, PANEL_LEFT + 6, y, TEXT_COLOR)

  return ui.pressed(PANEL_LEFT, y - 1, PANEL_WIDTH, LIST_STEP)
end

local function draw_files()
  if files == nil then
    return
  end

  local _, _, _, wheel = mouse()

  first_file = math.clamp(first_file - wheel * 3, 1, math.max(1, #files - VISIBLE_FILES + 1))
  text("Choose a sound", PANEL_LEFT, 76, TEXT_COLOR)
  fillrect(PANEL_LEFT, LIST_TOP - 2, PANEL_WIDTH, VISIBLE_FILES * LIST_STEP + 4, PANEL_COLOR)

  for i = first_file, math.min(first_file + VISIBLE_FILES - 1, #files) do
    if list_row(files[i].name, i - first_file + 1, false) then
      local is_ok = pcall(add_instrument, files[i])

      if not is_ok then say("Not a WAV file") end

      files = nil
      return
    end
  end

  if ui.button("Cancel", PANEL_LEFT, 334, PANEL_WIDTH, BUTTON_HEIGHT) then
    files = nil
  end
end

local function draw_envelope(instrument)
  for i, name in ENVELOPE do
    local y = 272 + (i - 1) * SLIDER_STEP
    local is_level = name == "sustain"
    local part = is_level and instrument[name] or math.sqrt(instrument[name] / LONGEST_TIME)
    local old_value = math.round(part * 100)
    local value = ui.slider(name, PANEL_LEFT + 64, y, 130, old_value, 0, 100)

    text(name:sub(1, 1):upper() .. name:sub(2), PANEL_LEFT, y + 2, TEXT_COLOR)
    text(is_level and value .. "%" or string.format("%.2f s", instrument[name]), PANEL_LEFT + 204, y + 2, TEXT_COLOR)

    if value ~= old_value then
      instrument[name] = is_level and value / 100 or (value / 100) ^ 2 * LONGEST_TIME
      mark_changed()
    end
  end
end

local function draw_instruments()
  text("Instruments", PANEL_LEFT, 76, TEXT_COLOR)
  fillrect(PANEL_LEFT, LIST_TOP - 2, PANEL_WIDTH, MOST_INSTRUMENTS * LIST_STEP + 2, PANEL_COLOR)

  for i, instrument in song.instruments do
    if list_row(string.format("%02d %s", i, instrument.path), i, i == selected_instrument) then
      selected_instrument = i
    end
  end

  if ui.button("Add", PANEL_LEFT, 250, 124, BUTTON_HEIGHT) then
    if #song.instruments < MOST_INSTRUMENTS then
      files = find_files()
    else
      say("Too many instruments")
    end
  end

  if ui.button("Delete", PANEL_LEFT + 130, 250, 126, BUTTON_HEIGHT) then
    remove_instrument()
  end

  if song.instruments[selected_instrument] then
    draw_envelope(song.instruments[selected_instrument])
  end

  text("A to K: note   Z X: octave " .. MIDDLE_OCTAVE + octave, PANEL_LEFT, 336, QUIET_COLOR)
  text("0-9: volume  O: off  Del: clear", PANEL_LEFT, 347, QUIET_COLOR)
end

function _draw()
  clear(BACKGROUND_COLOR)
  ui.start()

  draw_top()
  draw_order()
  draw_channel_volumes()
  draw_grid()

  if files then
    draw_files()
  else
    draw_instruments()
  end

  if needs_undo_step and not ui.is_mouse_down() then
    needs_undo_step = false
    undo.add(history, take_state())
  end
end
