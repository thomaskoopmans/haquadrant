-- Mock of jive.AppletMeta: provides string() backed by the applet strings.txt.
local AppletMeta = {}
AppletMeta.__index = AppletMeta

function AppletMeta:string(token, ...)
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

function AppletMeta:defaultSettings()
    return {}
end

return AppletMeta
