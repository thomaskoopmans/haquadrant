-- Pure helpers for the HAQuadrant applet. No Jive imports, so this file can
-- be unit tested with a plain Lua interpreter.

local math = require("math")
local string = require("string")
local os = require("os")
local pcall = pcall
local tonumber = tonumber
local tostring = tostring
local type = type

local _M = {}

-- Fibonacci-derived visual tokens. The sequence drives the type scale and
-- additive geometry. Legacy text rectangles and minimum font sizes remain
-- unchanged: they are accessibility contracts, not values to shrink merely
-- to make the numbers fit the sequence.
local FIBONACCI = { 1, 2, 3, 5, 8, 13, 21, 34, 55, 89, 144 }
local F = FIBONACCI
local DESIGN = {
    space = {
        hairline = F[2],   -- 2
        xs = F[3],         -- 3
        sm = F[4],         -- 5
        md = F[5],         -- 8
        lg = F[6],         -- 13
        xl = F[7],         -- 21
        xxl = F[8],        -- 34
        display = F[9],    -- 55
        hero = F[10],      -- 89
        mega = F[11],      -- 144
    },
    cardInset = F[3],
    accentWidth = F[2],
    -- Keep the established 24 px footer for the minimal, readable footer.
    footerH = 24,
    font = {
        quadrantLabel = F[8],       -- 34
        quadrantValue = F[10],      -- 89
        quadrantUnit = F[7],        -- 21
        clock = F[11],              -- 144
        clockFieldLabel = F[7],     -- 21
        clockFieldValue = F[9],     -- 55
        wattsonLabel = F[8],        -- 34
        wattsonValue = F[11],       -- 144
        wattsonUnit = F[8],         -- 34
        energyLabel = F[8],         -- 34
        energyValue = F[10],        -- 89
        energyUnit = F[8],          -- 34
        energyClock = F[8],         -- 34
        energyTemperature = F[8],   -- 34
        balance = F[8],             -- 34
        footer = F[7],              -- 21
        fallback = F[8],            -- 34
        empty = F[8],               -- 34
    },
    minFont = {
        quadrantLabel = 12,
        quadrantValue = 20,
        quadrantUnit = 12,
        clock = 48,
        clockFieldLabel = 12,
        clockFieldValue = 21,
        wattsonLabel = 18,
        wattsonValue = 64,
        wattsonUnit = 24,
        energyLabel = 16,
        energyValue = 36,
        energyUnit = 16,
        energyClock = 24,
        energyTemperature = 20,
        balance = 20,
        footer = 12,
        fallback = 20,
        empty = 16,
    },
}

local COLORS = {
    green   = 0x34D399FF,
    orange  = 0xFBBF24FF,
    red     = 0xF87171FF,
    blue    = 0x60A5FAFF,
    cyan    = 0x22D3EEFF,
    purple  = 0xA78BFAFF,
    magenta = 0xF472B6FF,
    value   = 0xF8FAFCFF,
    label   = 0x94A3B8FF,
    stale   = 0x78869AFF,
    bg      = 0x000000FF,
    panel   = 0x000000FF,
    panelAlt = 0x000000FF,
    border  = 0x2A2A2EFF,
    divider = 0x1F1F1FFF,
    accent  = 0x8B5CF6FF,
    clockText = 0xFFFFFFFF,
    energyLabel = 0xD5DEEBFF,
    energyPanel = 0x000000FF,
    energyPanelAlt = 0x000000FF,
    energyBorder = 0x2A2A2EFF,
    electric = 0xFBBF24FF,
    gas = 0x38BDF8FF,
    gaugeOff = 0x181818FF,
}

-- Dark variants keep the clock, Wattson and footer readable on the Touch.
local BG_COLORS = {
    green   = 0x063B2FFF,
    orange  = 0x3B2508FF,
    red     = 0x3B151FFF,
    blue    = 0x0B2545FF,
    cyan    = 0x083B4AFF,
    purple  = 0x251B4AFF,
    magenta = 0x3B1838FF,
}

function _M.fibonacci(index)
    if type(index) ~= "number"
        or index < 1 or index > #FIBONACCI or index % 1 ~= 0 then
        return nil
    end
    return FIBONACCI[index]
end

function _M.design()
    return DESIGN
end

-- Next candidate for the existing fitted-text loop. An odd Fibonacci start
-- gets one one-point step to rejoin the legacy even-size ladder; all later
-- steps retain the original two-point decrement. nil means the minimum was
-- already tried. Keeping this pure makes the compatibility ladder testable
-- without loading Jive.
function _M.nextFitSize(size, minSize, alignParity)
    if type(size) ~= "number" or type(minSize) ~= "number"
        or size <= minSize then
        return nil, false
    end
    local nextSize = alignParity and (size - 1) or (size - 2)
    return math.max(minSize, nextSize), false
end

-- Estimated fitting font size from a single measurement at startSize.
-- Text metrics scale roughly linearly with font size, so the fitting loop
-- can jump straight near its answer instead of rendering every candidate
-- size: on the Touch each candidate allocates a full text surface, and an
-- unfittable value (e.g. an ISO timestamp) used to allocate megabytes per
-- redraw. Returns nil when the measurement is unusable.
function _M.fitEstimate(startSize, minSize, measuredW, measuredH, rectW, rectH)
    if type(startSize) ~= "number" or type(minSize) ~= "number"
        or type(measuredW) ~= "number" or type(measuredH) ~= "number"
        or type(rectW) ~= "number" or type(rectH) ~= "number"
        or measuredW <= 0 or measuredH <= 0
        or rectW <= 0 or rectH <= 0 then
        return nil
    end
    local scale = math.min(rectW / measuredW, rectH / measuredH)
    local estimate = math.floor(startSize * scale)
    if estimate < minSize then
        estimate = minSize
    elseif estimate > startSize - 1 then
        estimate = startSize - 1
    end
    return estimate
end

function _M.colorRgba(name)
    if type(name) ~= "string" then
        return nil
    end
    return COLORS[name]
end

function _M.defaultColor(name)
    return COLORS[name] or COLORS.value
end

function _M.normalizeText(value)
    if value == nil then
        return nil
    end
    return tostring(value)
end

-- SqueezePlay uses inclusive x1/y1/x2/y2 coordinates, not width and height.
function _M.fillRect(surf, rect, color)
    if type(rect) ~= "table"
        or type(rect.x) ~= "number" or type(rect.y) ~= "number"
        or type(rect.w) ~= "number" or type(rect.h) ~= "number"
        or rect.w <= 0 or rect.h <= 0 then
        return nil
    end
    return surf:filledRectangle(
        rect.x,
        rect.y,
        rect.x + rect.w - 1,
        rect.y + rect.h - 1,
        color
    )
end

-- Interpolate 0xRRGGBBAA colors without Lua 5.2 bit operators or new modules.
function _M.mixColor(from, to, amount)
    if type(from) ~= "number" or type(to) ~= "number"
        or type(amount) ~= "number" then
        return nil
    end
    amount = math.max(0, math.min(1, amount))
    local function channel(color, divisor)
        return math.floor(color / divisor) % 0x100
    end
    local function mix(a, b)
        return math.floor(a + (b - a) * amount + 0.5)
    end
    local r = mix(channel(from, 0x1000000), channel(to, 0x1000000))
    local g = mix(channel(from, 0x10000), channel(to, 0x10000))
    local b = mix(channel(from, 0x100), channel(to, 0x100))
    local a = mix(from % 0x100, to % 0x100)
    return ((r * 0x100 + g) * 0x100 + b) * 0x100 + a
end

-- Relative cheapness is a bounded 0..100 score: 0 is expensive, 100 cheap.
-- Invalid and out-of-range values return nil so callers retain their fallback.
function _M.priceLevel(value)
    if type(value) ~= "number" and type(value) ~= "string" then
        return nil
    end
    local number = tonumber(value)
    if not number or number ~= number
        or number == math.huge or number == -math.huge
        or number < 0 or number > 100 then
        return nil
    end
    return number
end

-- Return bright accent and dark background colors. The two halves interpolate
-- red -> orange -> green and reuse the established semantic endpoint colors.
function _M.priceColors(value)
    local level = _M.priceLevel(value)
    if not level then
        return nil, nil
    end
    local accentFrom, accentTo, backgroundFrom, backgroundTo, amount
    if level <= 50 then
        accentFrom, accentTo = COLORS.red, COLORS.orange
        backgroundFrom, backgroundTo = BG_COLORS.red, BG_COLORS.orange
        amount = level / 50
    else
        accentFrom, accentTo = COLORS.orange, COLORS.green
        backgroundFrom, backgroundTo = BG_COLORS.orange, BG_COLORS.green
        amount = (level - 50) / 50
    end
    return _M.mixColor(accentFrom, accentTo, amount),
        _M.mixColor(backgroundFrom, backgroundTo, amount)
end

-- Paint a bounded vertical or horizontal gradient through the same inclusive
-- rectangle helper as every other applet rectangle. Adjacent strips share
-- exact boundaries, so there are no gaps and no zero-height C API calls.
function _M.fillGradient(surf, rect, from, to, steps, direction)
    if type(rect) ~= "table"
        or type(rect.x) ~= "number" or type(rect.y) ~= "number"
        or type(rect.w) ~= "number" or type(rect.h) ~= "number"
        or rect.w <= 0 or rect.h <= 0
        or type(from) ~= "number" or type(to) ~= "number" then
        return nil
    end
    if direction ~= nil and direction ~= "h" and direction ~= "v" then
        return nil
    end
    steps = math.floor(tonumber(steps) or 16)
    steps = math.max(1, math.min(32, steps))
    local horizontal = direction == "h"
    local length = horizontal and rect.w or rect.h
    local calls = 0
    for index = 0, steps - 1 do
        local first = math.floor(index * length / steps)
        local last = math.floor((index + 1) * length / steps)
        if last > first then
            local amount = steps == 1 and 0 or index / (steps - 1)
            local strip
            if horizontal then
                strip = {
                    x = rect.x + first,
                    y = rect.y,
                    w = last - first,
                    h = rect.h,
                }
            else
                strip = {
                    x = rect.x,
                    y = rect.y + first,
                    w = rect.w,
                    h = last - first,
                }
            end
            _M.fillRect(surf, strip, _M.mixColor(from, to, amount))
            calls = calls + 1
        end
    end
    return calls
end

function _M.insetRect(rect, pad)
    return {
        x = rect.x + pad,
        y = rect.y + pad,
        w = math.max(0, rect.w - 2 * pad),
        h = math.max(0, rect.h - 2 * pad),
    }
end

function _M.cardRect(rect)
    return _M.insetRect(rect, DESIGN.cardInset)
end

-- Additive visual geometry: the legacy layout functions below remain
-- unchanged for callers and regression tests that rely on their contracts.
function _M.clockLayout(w, h)
    local margin = DESIGN.space.xl
    local accentW = math.min(DESIGN.space.display, math.max(0, w - 2 * margin))
    local field = _M.clockFieldRect(1, w, h)
    local text, topY, bottomY
    if field then
        -- With fields present the digits own a Fibonacci-capped band at the
        -- top (space.mega = 144) instead of the full body, so the clock
        -- renders a step smaller and the fields below render larger.
        local bandY = DESIGN.space.md
        local bandH = math.min(DESIGN.space.mega,
            field.rule.y - DESIGN.space.sm - bandY)
        text = { x = 0, y = bandY, w = w, h = math.max(0, bandH) }
        topY = DESIGN.space.xs
        bottomY = h - DESIGN.space.md
    else
        -- Legacy rendering without fields keeps the full-body text rect and
        -- the original accent positions pixel-for-pixel.
        text = { x = 0, y = 0, w = w, h = h }
        topY = DESIGN.space.md
        bottomY = math.max(0, h - DESIGN.space.lg)
    end
    return {
        text = text,
        topAccent = {
            x = margin,
            y = topY,
            w = accentW,
            h = DESIGN.space.xs,
        },
        bottomAccent = {
            x = math.max(margin, w - margin - accentW),
            y = math.max(0, bottomY),
            w = accentW,
            h = DESIGN.space.xs,
        },
    }
end

-- Two fields share the lower margin below the digits. The value rectangle
-- uses the Fibonacci display height (55) so values render around 45 pt
-- instead of the previous ~17 pt; the label keeps its 21 pt row. Below
-- 224 px of body height, or on a narrow surface, retain the old clock
-- without additive fields rather than overlap or shrink the digits.
function _M.clockFieldRect(index, w, h)
    if (index ~= 1 and index ~= 2) or h < 224 then
        return nil
    end
    local margin = DESIGN.space.xl
    local gap = DESIGN.space.lg
    local available = w - 2 * margin - gap
    if available < 2 * DESIGN.space.display then
        return nil
    end
    local fieldW = math.floor(available / 2)
    local x = index == 1 and margin or margin + fieldW + gap
    local width = index == 2 and math.max(0, w - margin - x) or fieldW
    local labelH = DESIGN.space.xl
    local valueH = DESIGN.space.display
    local y = h - labelH - valueH - DESIGN.space.lg
    return {
        rule = {
            x = x,
            y = y - DESIGN.space.xs,
            w = width,
            h = DESIGN.space.hairline,
        },
        label = { x = x, y = y, w = width, h = labelH },
        value = { x = x, y = y + labelH, w = width, h = valueH },
    }
end

-- Five large Wattson segments above the footer. Kept as a compatibility
-- contract and as the small-height fallback for the additive gauge.
function _M.wattsonSegmentRect(index, w, bodyH)
    local margin = 12
    local gap = 6
    local segmentW = math.floor((w - 2 * margin - 4 * gap) / 5)
    local x = margin + (index - 1) * (segmentW + gap)
    local width = index == 5 and (w - margin - x) or segmentW
    return { x = x, y = bodyH - 30, w = width, h = 22 }
end

function _M.wattsonGaugeRect(index, w, bodyH)
    -- Legacy unit text ends at y=190. Below 224 px of body height the new
    -- gauge would move further into that text, so retain the old geometry.
    if bodyH < 224 then
        return _M.wattsonSegmentRect(index, w, bodyH)
    end
    local margin = DESIGN.space.lg
    local gap = DESIGN.space.md
    local height = DESIGN.space.xl
    local available = math.max(0, w - 2 * margin - 4 * gap)
    local segmentW = math.floor(available / 5)
    local x = margin + (index - 1) * (segmentW + gap)
    local width = index == 5 and math.max(0, w - margin - x) or segmentW
    return {
        x = x,
        y = math.max(0, bodyH - DESIGN.space.lg - height),
        w = width,
        h = height,
    }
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
    rotationSeconds = tonumber(rotationSeconds) or 10
    elapsedMs = tonumber(elapsedMs) or 0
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

-- Format a forecast boundary on the Touch's local clock. A different day is
-- shown as DD-MM HH:MM so "tomorrow" is not presented as if it were today.
-- Invalid or extreme values simply omit the optional time suffix.
function _M.formatWindowTime(epoch, now)
    if type(epoch) ~= "number" then
        return ""
    end
    local ok, result = pcall(function()
        local current = type(now) == "number" and now or os.time()
        local target = os.date("*t", epoch)
        local currentTable = os.date("*t", current)
        if not target or not currentTable then
            return ""
        end
        if target.year == currentTable.year and target.yday == currentTable.yday then
            return os.date("%H:%M", epoch)
        end
        return os.date("%d-%m %H:%M", epoch)
    end)
    if not ok or type(result) ~= "string" then
        return ""
    end
    return result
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
