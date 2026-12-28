-- The sounds that can go into a song: the built-in ones and the WAV files of a folder.
local BUILT_IN = { "square", "triangle", "saw", "sine", "noise", "kick", "snare", "hat" }
local LONGEST_SAMPLE = 0xFFFF * 2
local LONGEST_NAME = 22
local MIDPOINT = 128
local SAMPLES_PER_COLUMN = 24

-- A song plays a sample with this rate at the middle C, instead of 11025 Hz.
local MIDDLE_C_RATE = 8287.14
local BASE_NOTE = math.log(11025 / MIDDLE_C_RATE, 2) * 12

local sounds = {
  BASE_NOTE = BASE_NOTE,
  TOO_LONG = "Too long for a song",
  EMPTY = { name = "", samples = "", volume = 0, base_note = BASE_NOTE },
}

-- https://en.wikipedia.org/wiki/Linear_interpolation
local function resample(samples, count, repeats)
  local from = buffer.fromstring(samples)
  local length = buffer.len(from)
  local resampled = buffer.create(count)

  for i = 0, count - 1 do
    local position = i * length / count
    local index = position // 1
    local next_index = repeats and (index + 1) % length or math.min(index + 1, length - 1)
    local first, second = buffer.readu8(from, index), buffer.readu8(from, next_index)

    buffer.writeu8(resampled, i, math.round(first + (second - first) * (position - index)))
  end

  return buffer.tostring(resampled)
end

-- The middle C sounds the same as in playsound(). The lengths in a song are even.
function sounds.load(choice)
  local sound = loadsound(choice.file)
  local exact_count = #sound.samples * 2 ^ ((sound.base_note - BASE_NOTE) / 12)
  local count = math.max(math.round(exact_count / 2) * 2, 2)

  if count > LONGEST_SAMPLE then
    error(sounds.TOO_LONG, 0)
  end

  return {
    name = choice.name:sub(1, LONGEST_NAME),
    samples = resample(sound.samples, count, sound.repeats),
    volume = 1,
    base_note = BASE_NOTE - math.log(count / exact_count, 2) * 12,
    repeats = sound.repeats,
    loop_start = sound.loop_start * count // #sound.samples // 2 * 2,
  }
end

function sounds.find_choices(folder)
  local choices = {}

  for i, name in BUILT_IN do
    choices[i] = { name = name, file = name }
  end

  for _, name in ls(folder) do
    if name:lower():match("%.wav$") then
      table.insert(choices, { name = name, file = folder .. name })
    end
  end

  return choices
end

function sounds.for_new_song()
  local instruments = {}

  for i, name in BUILT_IN do
    instruments[i] = sounds.load({ name = name, file = name })
    instruments[i].is_from_start = true
  end

  return instruments
end

-- The lowest and highest point of the samples in each column.
function sounds.to_columns(samples, width, height)
  local columns = {}

  for column = 1, width do
    local first = (column - 1) * #samples // width + 1
    local last = math.max(first, column * #samples // width)
    local low, high = MIDPOINT, MIDPOINT

    for i = first, last, math.max(1, (last - first) // SAMPLES_PER_COLUMN) do
      local sample = samples:byte(i) or MIDPOINT
      low, high = math.min(low, sample), math.max(high, sample)
    end

    columns[column] = { top = (256 - high) * (height - 1) // 256, bottom = (256 - low) * (height - 1) // 256 }
  end

  return columns
end

return sounds
