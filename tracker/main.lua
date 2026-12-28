local ui = include("libui")
local uiplus = include("libuiplus")
local undo = include("libundo")
local patterns = include("patterns.lua")
local sounds = include("sounds.lua")

local CHANNELS = patterns.CHANNELS
local ROWS = patterns.ROWS
local MOST_INSTRUMENTS = 31
local MOST_PATTERNS = 128
local LONGEST_ORDER = 128
local LOUDEST_VOLUME = 64
local FINETUNES_PER_SEMITONE = 8
local SLOWEST_TEMPO = 32
local FASTEST_TEMPO = 255
local DEFAULT_TEMPO = 125
local PREVIEW_SECONDS = 1

local NOTE_KEYS = { "a", "w", "s", "e", "d", "f", "t", "g", "y", "h", "u", "j", "k" }
local HEX_DIGITS = "0123456789abcdef"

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
local ORDER_ROWS = 6
local GRID_LEFT = 26
local GRID_TOP = 36
local ROW_HEIGHT = 12
local VISIBLE_ROWS = 16
local COLUMN_WIDTH = 73

-- A cell has a note, a sample number and the three digits of an effect.
local FIELDS = {
  { left = 0, width = 24 }, { left = 27, width = 16 },
  { left = 46, width = 8 }, { left = 54, width = 8 }, { left = 62, width = 8 },
}
local NOTE_FIELD = 1
local SAMPLE_FIELD = 2
local EFFECT_FIELD = 3

local LIST_WIDTH = 150
local LIST_ROWS = 13
local LIST_ICONS_TOP = 204
local WAVE_LEFT = 162
local WAVE_WIDTH = 154
local WAVE_HEIGHT = 70
local SLIDERS_TOP = 98
local SLIDER_STEP = 32

local ACTIONS_TOP = 150
local TEMPO_LEFT = 180
local TEMPO_WIDTH = 88

local BACKGROUND_COLOR = 24
local PANEL_COLOR = 0
local BEAT_COLOR = 1
local CURSOR_COLOR = 26
local PLAY_COLOR = 17
local TEXT_COLOR = 3
local QUIET_COLOR = 2
local INSTRUMENT_COLOR = 14
local EFFECT_COLOR = 22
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
local REMOVE_ICON = 15
local AGAIN_ICON = 16

local icons = loadspr(appdir() .. "/icons.bmp", 16, 16)
local path = args[1] and fullpath(args[1])
local song = { name = "", instruments = {}, patterns = {}, order = { 1 }, repeats = true, loop_start = 1 }
local order_index = 1
local cursor_row, cursor_channel, cursor_field = 0, 0, NOTE_FIELD
local first_row = 0
local selected_instrument = 1
local last_effect, last_value = 0, 0
local octave = 4
local page = "Pattern"
local held_key = nil

---@type any
local choices = nil
local selected_choice = nil
local shown_sound = nil
local wave_columns = {}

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

local function read_cell()
  return patterns.read_cell(get_pattern(), cursor_row, cursor_channel)
end

local function write_cell(note, sample, effect, value)
  patterns.write_cell(get_pattern(), cursor_row, cursor_channel, note, sample, effect, value)
  mark_changed()
end

local function get_folder()
  return path and path:match("^.*/") or cwd() .. "/"
end

local function patterns_to_strings()
  local strings = {}

  for i, pattern in song.patterns do
    strings[i] = buffer.tostring(pattern)
  end

  return strings
end

-- The patterns use the numbers of the instruments, so empty slots have to stay in the list.
local function fill_empty_slots(instruments)
  local filled = {}

  for i = 1, MOST_INSTRUMENTS do
    filled[i] = instruments[i] or sounds.EMPTY
  end

  return filled
end

local function to_playable_song()
  local playable_song = table.clone(song)

  playable_song.instruments = fill_empty_slots(song.instruments)
  playable_song.patterns = patterns_to_strings()

  return playable_song
end

local function stop()
  stopsong()
  playing = nil
end

local function play_song()
  playsong(to_playable_song(), order_index)
  playing = "song"
  is_playing_outdated = false
end

-- The song ends with this pattern and repeats only this one, so it keeps the tempo from before.
local function play_pattern()
  local playable_song = to_playable_song()

  playable_song.order = table.move(song.order, 1, order_index, 1, {})
  playable_song.loop_start = order_index
  playsong(playable_song, order_index)
  playing = "pattern"
  is_playing_outdated = false
end

local function play_again()
  if playing == "song" then
    play_song()
  elseif playing == "pattern" then
    play_pattern()
  end
end

-- Changes are heard from the next start of the pattern.
local function follow_song()
  local playing_index, row = songposition()

  if playing_index == nil or row == nil then
    playing = nil
    return
  end

  order_index = playing_index

  if row < cursor_row and is_playing_outdated then
    play_again()
  end

  cursor_row = row
end

local function select_order(new_index)
  order_index = math.clamp(new_index, 1, #song.order)
  play_again()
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
  if #song.patterns >= MOST_PATTERNS or #song.order == LONGEST_ORDER then
    ui.toast("Song is full")
    return
  end

  table.insert(song.patterns, pattern)
  insert_order(#song.patterns)
end

local function remove_order()
  if #song.order == 1 then
    buffer.fill(get_pattern(), 0, 0)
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

local function move_down()
  if not playing then
    cursor_row = (cursor_row + 1) % ROWS
  end
end

local function get_heard_sound()
  if choices then
    return selected_choice and choices[selected_choice].sound
  end

  return song.instruments[selected_instrument]
end

local function release_note()
  if held_key then
    stopsound(held_key.channel)
    held_key = nil
  end
end

local function press_note(number)
  local sound = get_heard_sound()
  local note = math.min((octave - patterns.LOWEST_OCTAVE) * patterns.NOTES_PER_OCTAVE + number, patterns.NOTE_COUNT)

  if sound == nil then
    ui.toast("No sound here")
    return
  end

  release_note()
  playsound(sound, cursor_channel, note - patterns.MIDDLE_NOTE)
  held_key = { key = NOTE_KEYS[number], channel = cursor_channel }

  if page == "Pattern" then
    local _, _, effect, value = read_cell()

    write_cell(note, selected_instrument, effect, value)
    move_down()
  end
end

local function set_effect(effect, value)
  local note, sample = read_cell()

  write_cell(note, sample, effect, value)
end

local function type_sample_digit(digit)
  local note, sample, effect, value = read_cell()
  local new_sample = (sample * 10 + digit) % 100

  write_cell(note, new_sample <= MOST_INSTRUMENTS and new_sample or digit, effect, value)
end

local function type_effect_digit(digit)
  local _, _, effect, value = read_cell()

  if cursor_field == EFFECT_FIELD then
    effect = digit
  elseif cursor_field == EFFECT_FIELD + 1 then
    value = digit * 16 + value % 16
  else
    value = value // 16 * 16 + digit
  end

  set_effect(effect, value)
  last_effect, last_value = effect, value

  if cursor_field < #FIELDS then
    cursor_field += 1
  else
    cursor_field = EFFECT_FIELD
    move_down()
  end
end

local function delete_field()
  local note, sample, effect, value = read_cell()

  if cursor_field >= EFFECT_FIELD then
    write_cell(note, sample, 0, 0)
  elseif cursor_field == SAMPLE_FIELD then
    write_cell(note, 0, effect, value)
  else
    write_cell(nil, 0, effect, value)
  end

  move_down()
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
    name = song.name,
    instruments = clone_all(song.instruments),
    patterns = patterns_to_strings(),
    order = table.clone(song.order),
    repeats = song.repeats,
    loop_start = song.loop_start,
    order_index = order_index,
  }
end

local function use_song(state)
  song = table.clone(state)
  song.instruments, song.order, song.patterns = clone_all(state.instruments), table.clone(state.order), {}

  for i, pattern in state.patterns do
    song.patterns[i] = buffer.fromstring(pattern .. string.rep("\0", patterns.SIZE - #pattern))
  end
end

local function change_history(direction)
  local state = direction(history)

  if state then
    use_song(state)
    mark_changed()
    needs_undo_step = false
    select_order(state.order_index)
  end
end

-- The sounds that a new song starts with are only saved when the song uses them.
local function store_song(new_path)
  local saved_song = to_playable_song()
  local is_used = patterns.find_used_samples(song.patterns)

  for i, instrument in saved_song.instruments do
    if instrument.is_from_start and not is_used[i] then
      saved_song.instruments[i] = sounds.EMPTY
    end
  end

  storesong(new_path, saved_song)
  path = new_path
  is_changed = false
end

local function save(on_saved)
  uiplus.save(path, ".mod", store_song, on_saved)
end

local function save_as()
  uiplus.save_box(path, ".mod", store_song)
end

local function close_choices()
  choices, selected_choice = nil, nil
  stopsound(cursor_channel)
end

local function leave()
  if choices then
    close_choices()
  elseif is_changed then
    uiplus.leave_box(save)
  else
    exit()
  end
end

local function open_song()
  local loaded_song = loadsong(path)

  for i, instrument in loaded_song.instruments do
    if #instrument.samples == 0 and instrument.name == "" then
      loaded_song.instruments[i] = nil
    end
  end

  use_song(loaded_song)
end

function _init()
  if path and fstat(path) == "file" then
    open_song()
  else
    song.instruments = sounds.for_new_song()
    song.patterns[1] = buffer.create(patterns.SIZE)
  end

  history = undo.new(take_state())
end

local function move_cursor(step)
  local position = (cursor_channel * #FIELDS + cursor_field - 1 + step) % (CHANNELS * #FIELDS)

  cursor_channel, cursor_field = position // #FIELDS, position % #FIELDS + 1
end

local function use_note_keys()
  for number, name in NOTE_KEYS do
    if keyp(name) then press_note(number) end
  end
end

local function use_digit_keys()
  for digit = 0, 15 do
    if not keyp(HEX_DIGITS:sub(digit + 1, digit + 1)) then
      continue
    end

    if cursor_field >= EFFECT_FIELD then
      type_effect_digit(digit)
    elseif cursor_field == SAMPLE_FIELD and digit < 10 then
      type_sample_digit(digit)
    elseif cursor_field == NOTE_FIELD and digit < 10 then
      set_effect(patterns.VOLUME_EFFECT, math.round(digit / 9 * LOUDEST_VOLUME))
      move_down()
    end
  end
end

local function use_pattern_keys()
  if keyp("up", true) then cursor_row = (cursor_row - 1) % ROWS end
  if keyp("down", true) then cursor_row = (cursor_row + 1) % ROWS end
  if keyp("pageup", true) then cursor_row = math.max(cursor_row - VISIBLE_ROWS, 0) end
  if keyp("pagedown", true) then cursor_row = math.min(cursor_row + VISIBLE_ROWS, ROWS - 1) end
  if keyp("left", true) then move_cursor(-1) end
  if keyp("right", true) then move_cursor(1) end
  if keyp("delete", true) or keyp("backspace", true) then delete_field() end

  if keyp("o") then
    set_effect(patterns.VOLUME_EFFECT, 0)
    move_down()
  end

  if keyp("r", true) then
    set_effect(last_effect, last_value)
    move_down()
  end

  use_digit_keys()

  if cursor_field < EFFECT_FIELD then
    use_note_keys()
  end
end

local function use_sound_keys()
  if not choices then
    if keyp("up", true) then selected_instrument = math.max(selected_instrument - 1, 1) end
    if keyp("down", true) then selected_instrument = math.min(selected_instrument + 1, MOST_INSTRUMENTS) end
  end

  use_note_keys()
end

local function use_song_keys()
  if keyp("left", true) then select_order(order_index - 1) end
  if keyp("right", true) then select_order(order_index + 1) end

  use_note_keys()
end

local PAGE_KEYS = { Pattern = use_pattern_keys, Sounds = use_sound_keys, Song = use_song_keys }

function _update()
  if held_key and not key(held_key.key) then
    release_note()
  end

  if ui.is_popup_open() then
    return
  end

  if playing then
    follow_song()
  end

  if key("ctrl") then
    if keyp("s") then save() end
    return
  end

  if keyp("tab") then page = PAGES[table.find(PAGES, page) % #PAGES + 1] end

  PAGE_KEYS[page]()
end

local function change_octave(step)
  octave = math.clamp(octave + step, patterns.LOWEST_OCTAVE, patterns.HIGHEST_OCTAVE)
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
    mark_changed()
  end

  if i == song.loop_start then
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
    add_pattern(buffer.create(patterns.SIZE))
  end

  if icon_button("Copy pattern", COPY_ICON, LEFT + ICON_STEP, ACTIONS_TOP) then
    add_pattern(buffer.fromstring(buffer.tostring(get_pattern())))
  end

  if icon_button("Play again", AGAIN_ICON, LEFT + 2 * ICON_STEP, ACTIONS_TOP) then
    insert_order(song.order[order_index])
  end

  if icon_button("Remove pattern", REMOVE_ICON, LEFT + 3 * ICON_STEP, ACTIONS_TOP) then
    remove_order()
  end
end

-- The tempo of the song is an effect in its first row.
local function draw_tempo()
  local first_pattern = song.patterns[song.order[1]]
  local tempo = patterns.find_tempo(first_pattern) or DEFAULT_TEMPO
  local left = TEMPO_LEFT + 48
  local new_tempo = ui.stepper(tostring(tempo), tempo, SLOWEST_TEMPO, FASTEST_TEMPO, left, ACTIONS_TOP - 1, TEMPO_WIDTH)

  text("Tempo", TEMPO_LEFT, ACTIONS_TOP + 3, TEXT_COLOR)

  if new_tempo == tempo then
    return
  elseif patterns.set_tempo(first_pattern, new_tempo) then
    mark_changed()
  else
    ui.toast("No free effect in the first row")
  end
end

local function draw_song()
  draw_order(ORDER_ROWS)
  draw_order_actions()
  draw_tempo()
  ui.status("Pattern " .. song.order[order_index], "Right click: repeat here")
end

local function draw_cell(row, channel, x, y)
  local note, sample, effect, value = patterns.read_cell(get_pattern(), row, channel)
  local has_effect = effect > 0 or value > 0

  text(patterns.note_name(note), x, y, note and TEXT_COLOR or QUIET_COLOR)

  if sample > 0 then
    text(string.format("%02d", sample), x + FIELDS[SAMPLE_FIELD].left, y, INSTRUMENT_COLOR)
  end

  text(
    has_effect and string.format("%X%02X", effect, value) or "...",
    x + FIELDS[EFFECT_FIELD].left, y, has_effect and EFFECT_COLOR or QUIET_COLOR
  )
end

local function click_grid()
  local mouse_x, mouse_y = mouse()

  if not ui.pressed(GRID_LEFT, GRID_TOP, CHANNELS * COLUMN_WIDTH, VISIBLE_ROWS * ROW_HEIGHT) then
    return
  end

  local x = mouse_x - GRID_LEFT

  cursor_channel = math.min(x // COLUMN_WIDTH, CHANNELS - 1)

  for i, field in FIELDS do
    if x - cursor_channel * COLUMN_WIDTH >= field.left then
      cursor_field = i
    end
  end

  if not playing then
    cursor_row = first_row + (mouse_y - GRID_TOP) // ROW_HEIGHT
  end
end

local function draw_grid()
  first_row = math.clamp(first_row, cursor_row - VISIBLE_ROWS + 3, cursor_row - 2)
  first_row = math.clamp(first_row, 0, ROWS - VISIBLE_ROWS)

  fillrect(LEFT, GRID_TOP, PAGE_WIDTH, VISIBLE_ROWS * ROW_HEIGHT, PANEL_COLOR)

  for row = first_row, first_row + VISIBLE_ROWS - 1 do
    local y = GRID_TOP + (row - first_row) * ROW_HEIGHT

    if playing and row == cursor_row then
      fillrect(LEFT, y, PAGE_WIDTH, ROW_HEIGHT, PLAY_COLOR)
    elseif row % 4 == 0 then
      fillrect(LEFT, y, PAGE_WIDTH, ROW_HEIGHT, BEAT_COLOR)
    end

    if row == cursor_row then
      local field = FIELDS[cursor_field]
      fillrect(GRID_LEFT + cursor_channel * COLUMN_WIDTH + field.left - 1, y, field.width + 1, ROW_HEIGHT, CURSOR_COLOR)
    end

    text(string.format("%02d", row), LEFT + 2, y, QUIET_COLOR)

    for channel = 0, CHANNELS - 1 do
      draw_cell(row, channel, GRID_LEFT + channel * COLUMN_WIDTH, y)
    end
  end

  for channel = 1, CHANNELS - 1 do
    local x = GRID_LEFT + channel * COLUMN_WIDTH - 2
    line(x, GRID_TOP, x, GRID_TOP + VISIBLE_ROWS * ROW_HEIGHT - 1, BACKGROUND_COLOR)
  end

  click_grid()
end

local function draw_pattern()
  local _, _, effect, value = read_cell()

  draw_order(1)
  draw_grid()
  ui.status(patterns.describe_effect(effect, value), "Octave " .. octave)
end

local function show_wave(sound)
  if sound ~= shown_sound then
    shown_sound = sound
    wave_columns = sound and sounds.to_columns(sound.samples, WAVE_WIDTH, WAVE_HEIGHT) or {}
  end

  fillrect(WAVE_LEFT, PAGE_TOP, WAVE_WIDTH, WAVE_HEIGHT, PANEL_COLOR)

  for i, column in wave_columns do
    local x = WAVE_LEFT + i - 1
    line(x, PAGE_TOP + column.top, x, PAGE_TOP + column.bottom, EFFECT_COLOR)
  end
end

local function draw_setting(name, label, row, value, low, high)
  local y = SLIDERS_TOP + (row - 1) * SLIDER_STEP

  text(name, WAVE_LEFT, y, TEXT_COLOR)
  text(label, WAVE_LEFT + WAVE_WIDTH - #label * 8, y, QUIET_COLOR)

  return ui.slider(name, WAVE_LEFT, y + 14, WAVE_WIDTH, value, low, high)
end

local function draw_settings(instrument)
  local old_volume = math.round(instrument.volume * LOUDEST_VOLUME)
  local old_finetune = math.round((sounds.BASE_NOTE - instrument.base_note) * FINETUNES_PER_SEMITONE)
  local volume = draw_setting("Volume", tostring(old_volume), 1, old_volume, 0, LOUDEST_VOLUME)
  local finetune = draw_setting("Finetune", tostring(old_finetune), 2, old_finetune, -8, 7)
  local size = #instrument.samples .. " bytes"

  text("Size", WAVE_LEFT, SLIDERS_TOP + 2 * SLIDER_STEP, TEXT_COLOR)
  text(size, WAVE_LEFT + WAVE_WIDTH - #size * 8, SLIDERS_TOP + 2 * SLIDER_STEP, QUIET_COLOR)

  if volume ~= old_volume or finetune ~= old_finetune then
    instrument.volume = volume / LOUDEST_VOLUME
    instrument.base_note = sounds.BASE_NOTE - finetune / FINETUNES_PER_SEMITONE
    instrument.is_from_start = nil
    mark_changed()
  end
end

local function draw_instrument(number, x, y)
  local instrument = song.instruments[number]

  text(string.format("%02d", number), x + 4, y + 1, INSTRUMENT_COLOR)

  if instrument then
    text(instrument.name ~= "" and instrument.name or "sample", x + 26, y + 1, TEXT_COLOR)
  end
end

local function draw_choice(number, x, y)
  local name = choices[number].name

  drawspr(icons, WAVE_ICONS[name] or NOTE_ICON, x + 2, y - 1)
  text(name, x + 26, y + 1, TEXT_COLOR)
end

-- A repeating sound fades out, because it has no end.
local function play_preview(sound)
  local preview = table.clone(sound)

  if sound.repeats then
    preview.decay, preview.sustain = PREVIEW_SECONDS, 0
  end

  playsound(preview, cursor_channel)
end

local function select_choice(number)
  local choice = choices[number]
  local is_ok, sound = pcall(sounds.load, choice)

  if is_ok then
    choice.sound = sound
    selected_choice = number
    play_preview(sound)
  else
    ui.toast(sound == sounds.TOO_LONG and sound or "Not a WAV file")
  end
end

-- The list shows what can go into the slot of the selected instrument.
local function draw_choices()
  local new_choice = ui.list(choices, selected_choice, LEFT, PAGE_TOP, LIST_WIDTH, LIST_ROWS, draw_choice)
  local sound = selected_choice and choices[selected_choice].sound

  show_wave(sound)

  if new_choice ~= selected_choice then
    select_choice(new_choice)
  end

  if ui.button("OK", LEFT, LIST_ICONS_TOP, 70, ICON_SIZE) and sound then
    song.instruments[selected_instrument] = sound
    close_choices()
    mark_changed()
  elseif ui.button("Cancel", LEFT + 80, LIST_ICONS_TOP, 70, ICON_SIZE) then
    close_choices()
  end
end

local SLOTS = table.create(MOST_INSTRUMENTS, "")

local function draw_instruments()
  selected_instrument = ui.list(SLOTS, selected_instrument, LEFT, PAGE_TOP, LIST_WIDTH, LIST_ROWS, draw_instrument)

  local instrument = song.instruments[selected_instrument]

  show_wave(instrument)

  if instrument then
    draw_settings(instrument)
  end

  if icon_button("Choose a sound", NEW_ICON, LEFT, LIST_ICONS_TOP) then
    choices = sounds.find_choices(get_folder())
  end

  if icon_button("Delete sound", REMOVE_ICON, LEFT + ICON_STEP, LIST_ICONS_TOP) and instrument then
    song.instruments[selected_instrument] = nil
    mark_changed()
  end
end

local function draw_sounds()
  if choices then
    draw_choices()
  else
    draw_instruments()
  end

  ui.status("Octave " .. octave, "A-K listen")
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
