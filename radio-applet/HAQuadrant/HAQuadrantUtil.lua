-- Pure helpers for the HAQuadrant applet. No Jive imports, so this file can
-- be unit tested with a plain Lua interpreter.

local math = require("math")
local string = require("string")
local tonumber = tonumber
local tostring = tostring
local type = type

local _M = {}

local COLORS = {
    green   = 0x00CC00FF,
    orange  = 0xFFA500FF,
    red     = 0xCC0000FF,
    blue    = 0x3498DBFF,
    cyan    = 0x00C8FFFF,
    purple  = 0xB07CC6FF,
    magenta = 0xFF4FD8FF,
    value   = 0xF5F7FAFF,
    label   = 0x7E8898FF,
    stale   = 0x606875FF,
    bg      = 0x0A0C10FF,
    divider = 0x2A3240FF,
    clockText = 0xFFFFFFFF,
    energyLabel = 0xC7D2E4FF,
    energyPanel = 0x101F33FF,
    energyPanelAlt = 0x182538FF,
    energyBorder = 0x3A4A5FFF,
    electric = 0xFFD54AFF,
    gas = 0x36C5F0FF,
    gaugeOff = 0x273142FF,
}

-- Dark variants keep the clock, Wattson and footer readable on the Touch.
local BG_COLORS = {
    green   = 0x004D26FF,
    orange  = 0x7A3E00FF,
    red     = 0x5A0E0EFF,
    blue    = 0x062B5AFF,
    cyan    = 0x00505AFF,
    purple  = 0x3B1657FF,
    magenta = 0x5A1245FF,
}

function _M.colorRgba(name)
    if type(name) ~= "string" then
        return nil
    end
    return COLORS[name]
end

function _M.defaultColor(name)
    return COLORS[name] or COLORS.value
end

-- SqueezePlay uses inclusive x1/y1/x2/y2 coordinates, not width and height.
function _M.fillRect(surf, rect, color)
    return surf:filledRectangle(
        rect.x,
        rect.y,
        rect.x + rect.w - 1,
        rect.y + rect.h - 1,
        color
    )
end

function _M.backgroundRgba(name)
    if type(name) ~= "string" then
        return COLORS.bg
    end
    return BG_COLORS[name] or COLORS.bg
end

function _M.formatClock(hour, minute)
    hour = tonumber(hour) or 0
    minute = tonumber(minute) or 0
    return string.format("%02d:%02d", hour, minute)
end

-- index 1..4: 1 top-left, 2 top-right, 3 bottom-left, 4 bottom-right
function _M.quadrantRect(index, w, h)
    local halfW = math.floor(w / 2)
    local halfH = math.floor(h / 2)
    local right  = (index == 2 or index == 4)
    local bottom = (index == 3 or index == 4)
    return {
        x = right and halfW or 0,
        y = bottom and halfH or 0,
        w = right and (w - halfW) or halfW,
        h = bottom and (h - halfH) or halfH,
    }
end

function _M.nextScreenIndex(current, count)
    if count <= 1 then
        return 1
    end
    local nextIndex = current + 1
    if nextIndex > count then
        nextIndex = 1
    end
    return nextIndex
end

function _M.remainingSeconds(rotationSeconds, elapsedMs)
    local remaining = rotationSeconds - math.floor(elapsedMs / 1000)
    if remaining < 0 then
        remaining = 0
    end
    return remaining
end

function _M.clampRotation(n)
    n = tonumber(n) or 10
    if n < 3 then n = 3 end
    if n > 300 then n = 300 end
    return math.floor(n)
end

-- Five large Wattson segments above the footer.
function _M.wattsonSegmentRect(index, w, bodyH)
    local margin = 12
    local gap = 6
    local segmentW = math.floor((w - 2 * margin - 4 * gap) / 5)
    local x = margin + (index - 1) * (segmentW + gap)
    local width = index == 5 and (w - margin - x) or segmentW
    return { x = x, y = bodyH - 30, w = width, h = 22 }
end

-- Photo-inspired energy layout for the Touch's 480x272 screen.
function _M.energyLayout(w, h)
    local margin = 12
    local gap = 8
    local footerH = 24
    local tileY = 52
    local balanceY = h - footerH - 56
    local tileW = math.floor((w - 2 * margin - gap) / 2)
    local tileH = balanceY - tileY - 8
    return {
        footerH = footerH,
        top = { x = 0, y = 0, w = w, h = 44 },
        clock = { x = margin, y = 4, w = 140, h = 36 },
        temperature = { x = w - 160, y = 4, w = 148, h = 36 },
        tile1 = { x = margin, y = tileY, w = tileW, h = tileH },
        tile2 = {
            x = margin + tileW + gap,
            y = tileY,
            w = w - 2 * margin - tileW - gap,
            h = tileH,
        },
        balance = { x = margin, y = balanceY, w = w - 2 * margin, h = 44 },
    }
end

function _M.cellText(cell, includeLabel)
    if type(cell) ~= "table" then
        return ""
    end
    local text = tostring(cell.value or "--")
    local unit = tostring(cell.unit or "")
    if unit ~= "" then
        text = text .. " " .. unit
    end
    if includeLabel then
        local label = tostring(cell.label or "")
        if label ~= "" then
            text = label .. "  " .. text
        end
    end
    return text
end

return _M
