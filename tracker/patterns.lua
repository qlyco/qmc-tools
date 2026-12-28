-- The cells of a MOD pattern, with 4 bytes each.
-- https://www.oocities.org/SiliconValley/Way/1387/modformat.html
local CHANNELS = 4
local ROWS = 64
local CELL_SIZE = 4

local NOTE_NAMES = { "C-", "C#", "D-", "D#", "E-", "F-", "F#", "G-", "G#", "A-", "A#", "B-" }
local NOTES_PER_OCTAVE = #NOTE_NAMES
local VOLUME_EFFECT = 0xC
local TEMPO_EFFECT = 0xF
local SLOWEST_TEMPO = 32

-- The periods from C-2 to B-6, where C-4 is the middle C. ProTracker only has the 3 octaves in the middle, as 1 to 3.
local LOWEST_OCTAVE = 2
local PERIODS = {
  1712, 1616, 1525, 1440, 1357, 1281, 1209, 1141, 1077, 1017, 961, 907,
  856, 808, 762, 720, 678, 640, 604, 570, 538, 508, 480, 453,
  428, 404, 381, 360, 339, 320, 302, 285, 269, 254, 240, 226,
  214, 202, 190, 180, 170, 160, 151, 143, 135, 127, 120, 113,
  107, 101, 95, 90, 85, 80, 76, 71, 67, 64, 60, 57,
}

local EFFECTS = {
  [0x0] = "Arpeggio", [0x1] = "Slide up", [0x2] = "Slide down", [0x3] = "Slide to note", [0x4] = "Vibrato",
  [0x5] = "Slide to note, volume slide", [0x6] = "Vibrato, volume slide", [0x7] = "Tremolo", [0x8] = "Panning",
  [0x9] = "Sample offset", [0xA] = "Volume slide", [0xB] = "Position jump", [0xC] = "Volume",
  [0xD] = "Pattern break", [0xF] = "Speed or tempo",
}

local EXTENDED_EFFECTS = {
  [0x0] = "Filter", [0x1] = "Fine slide up", [0x2] = "Fine slide down", [0x3] = "Glissando",
  [0x4] = "Vibrato waveform", [0x5] = "Finetune", [0x6] = "Pattern loop", [0x7] = "Tremolo waveform", [0x8] = "Panning",
  [0x9] = "Retrigger note", [0xA] = "Fine volume slide up", [0xB] = "Fine volume slide down", [0xC] = "Cut note",
  [0xD] = "Delay note", [0xE] = "Pattern delay", [0xF] = "Invert loop",
}

local patterns = {
  CHANNELS = CHANNELS,
  ROWS = ROWS,
  SIZE = ROWS * CHANNELS * CELL_SIZE,
  NOTES_PER_OCTAVE = NOTES_PER_OCTAVE,
  NOTE_COUNT = #PERIODS,
  MIDDLE_NOTE = 2 * NOTES_PER_OCTAVE + 1,
  LOWEST_OCTAVE = LOWEST_OCTAVE,
  HIGHEST_OCTAVE = LOWEST_OCTAVE + #PERIODS // NOTES_PER_OCTAVE - 1,
  VOLUME_EFFECT = VOLUME_EFFECT,
}

local function to_note(period)
  local note = math.round(math.log(PERIODS[1] / period, 2) * NOTES_PER_OCTAVE) + 1

  return math.clamp(note, 1, #PERIODS)
end

-- Returns the note, or nil without one, the sample number, the effect and its value.
function patterns.read_cell(pattern, row, channel)
  local start = (row * CHANNELS + channel) * CELL_SIZE
  local first, second = buffer.readu8(pattern, start), buffer.readu8(pattern, start + 1)
  local third, value = buffer.readu8(pattern, start + 2), buffer.readu8(pattern, start + 3)
  local period = first % 16 * 256 + second

  return period > 0 and to_note(period) or nil, first // 16 * 16 + third // 16, third % 16, value
end

function patterns.write_cell(pattern, row, channel, note, sample, effect, value)
  local start = (row * CHANNELS + channel) * CELL_SIZE
  local period = note and PERIODS[note] or 0

  buffer.writeu8(pattern, start, sample // 16 * 16 + period // 256)
  buffer.writeu8(pattern, start + 1, period % 256)
  buffer.writeu8(pattern, start + 2, sample % 16 * 16 + effect)
  buffer.writeu8(pattern, start + 3, value)
end

function patterns.note_name(note)
  if note == nil then
    return "..."
  end

  return NOTE_NAMES[(note - 1) % NOTES_PER_OCTAVE + 1] .. (note - 1) // NOTES_PER_OCTAVE + LOWEST_OCTAVE
end

function patterns.describe_effect(effect, value)
  if effect == 0 and value == 0 then
    return ""
  elseif effect == 0xE then
    return EXTENDED_EFFECTS[value // 16] .. " " .. value % 16
  end

  return EFFECTS[effect] .. " " .. value
end

function patterns.find_used_samples(all_patterns)
  local is_used = {}

  for _, pattern in all_patterns do
    for row = 0, ROWS - 1 do
      for channel = 0, CHANNELS - 1 do
        local _, sample = patterns.read_cell(pattern, row, channel)
        is_used[sample] = true
      end
    end
  end

  return is_used
end

function patterns.find_tempo(pattern)
  for channel = 0, CHANNELS - 1 do
    local _, _, effect, value = patterns.read_cell(pattern, 0, channel)

    if effect == TEMPO_EFFECT and value >= SLOWEST_TEMPO then
      return value, channel
    end
  end

  return nil, nil
end

-- Returns false when all effects of the first row are used.
function patterns.set_tempo(pattern, tempo)
  local _, tempo_channel = patterns.find_tempo(pattern)

  for channel = tempo_channel or CHANNELS - 1, 0, -1 do
    local note, sample, effect, value = patterns.read_cell(pattern, 0, channel)

    if channel == tempo_channel or effect == 0 and value == 0 then
      patterns.write_cell(pattern, 0, channel, note, sample, TEMPO_EFFECT, tempo)
      return true
    end
  end

  return false
end

return patterns
