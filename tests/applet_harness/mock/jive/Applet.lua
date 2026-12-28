-- Mock of jive.Applet base class.
local Applet = {}
Applet.__index = Applet

function Applet:string(token, ...)
    local table = rawget(self, "_strings") or _G.__appletStrings or {}
    local value = table[token]
    if value == nil then
        return token
    end
    if select("#", ...) > 0 then
        return string.format(value, ...)
    end
    return value
end

function Applet:getSettings()
    return rawget(self, "_settings") or {}
end

function Applet:init() end
function Applet:free() end

return Applet
