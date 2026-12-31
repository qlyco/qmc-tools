-- Loads and saves the model and its image.
local ui = include("libui")
local uiplus = include("libuiplus")
local brush = include("brush.lua")
local constants = include("constants.lua")
local editor = include("editor.lua")
local files = include("files.lua")
local sheet = include("sheet.lua")
local swatches = include("swatches.lua")

local PALETTE_NAME = "palette.png"

local model = {}

local function use_texture(texture, texture_path)
  editor.image = { path = texture_path, texture = texture, width = texture.width, height = texture.height }
  editor.area = sheet.tile_at(editor.image, 0, 0, brush.is_triangle(editor.area))
  editor.update_mesh()
end

function model.load_image(new_path)
  local is_ok, texture = pcall(loadspr, new_path)

  if not is_ok then
    ui.toast((tostring(texture):gsub("^.*/", "")))
    return
  end

  loadpalette(new_path)
  use_texture(texture, new_path)
end

-- The colors of qmc as an image. It gets its file when the model is saved.
function model.use_palette()
  local palette_path = editor.folder .. "/" .. PALETTE_NAME

  if fstat(palette_path) then
    model.load_image(palette_path)
  else
    palette()
    use_texture(swatches.create(), nil)
  end
end

local function find_images()
  local names = {}

  for _, name in fstat(editor.folder .. "/") == "folder" and ls(editor.folder .. "/") or {} do
    if name:lower():match("%.png$") and name ~= PALETTE_NAME then table.insert(names, name) end
  end

  return names
end

function model.store_model(new_path)
  if editor.image.path == nil then
    editor.image.path = (new_path:match("^.*/") or "") .. PALETTE_NAME
    if not fstat(editor.image.path) then storespr(editor.image.path, editor.image.texture) end
  end

  files.store(new_path, editor.scene, editor.image.path)
  editor.path = new_path
  editor.is_changed = false
end

function model.save(on_saved)
  uiplus.save(editor.path, ".obj", model.store_model, on_saved)
end

function model.leave()
  if editor.is_changed then uiplus.leave_box(model.save) else exit() end
end

function model.choose_image()
  local choices = { { "Palette", model.use_palette } }

  for _, name in find_images() do
    table.insert(choices, { name, function() model.load_image(editor.folder .. "/" .. name) end })
  end

  ui.menu(choices, 0, constants.VIEW_TOP)
end

function model.open_model()
  local image_path

  editor.scene, image_path = files.load(editor.path)

  if not files.is_own(editor.path) then
    editor.path = nil
    ui.toast("Opened as a copy")
  end

  return image_path
end

return model
