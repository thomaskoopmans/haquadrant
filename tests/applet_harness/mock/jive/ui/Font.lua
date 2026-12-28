-- Mock of jive.ui.Font.
local Font = {}

function Font:load(path, size)
    return { path = path, size = size }
end

return Font
