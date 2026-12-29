package.path = "./radio-applet/?.lua;" .. package.path
local Util = require("HAQuadrant.HAQuadrantUtil")

local function eq(actual, expected, msg)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s",
            msg, tostring(expected), tostring(actual)), 2)
    end
end

local function ok(value, msg)
    if not value then
        error(msg, 2)
    end
end

local function contains(values, expected)
    for i = 1, #values do
        if values[i] == expected then
            return true
        end
    end
    return false
end

-- Modern semantic palette. Perl keeps the color names and thresholds; these
-- RGBA values are the Lua rendering side of that contract.
eq(Util.colorRgba("green"), 0x34D399FF, "green rgba")
eq(Util.colorRgba("orange"), 0xFBBF24FF, "orange rgba")
eq(Util.colorRgba("red"), 0xF87171FF, "red rgba")
eq(Util.colorRgba("blue"), 0x60A5FAFF, "blue rgba")
eq(Util.colorRgba("cyan"), 0x22D3EEFF, "cyan rgba")
eq(Util.colorRgba("purple"), 0xA78BFAFF, "purple rgba")
eq(Util.colorRgba("magenta"), 0xF472B6FF, "magenta rgba")
eq(Util.colorRgba("value"), 0xF8FAFCFF, "value rgba")
eq(Util.colorRgba("label"), 0x94A3B8FF, "label rgba")
eq(Util.colorRgba("panel"), 0x000000FF, "panel is black")
eq(Util.colorRgba("panelAlt"), 0x000000FF, "alternate panel is black")
eq(Util.colorRgba("energyPanel"), 0x000000FF, "energy panel is black")
eq(Util.colorRgba("energyPanelAlt"), 0x000000FF, "energy alternate panel is black")
eq(Util.colorRgba("gaugeOff"), 0x181818FF, "inactive gauge is neutral dark gray")
eq(Util.colorRgba("accent"), 0x8B5CF6FF, "accent rgba")
eq(Util.colorRgba(nil), nil, "nil color")
eq(Util.colorRgba("bogus"), nil, "unknown color")
eq(Util.defaultColor("bogus"), Util.colorRgba("value"), "default color fallback")
eq(Util.mixColor(0x000000FF, 0xFFFFFFFF, 0), 0x000000FF, "gradient starts exactly")
eq(Util.mixColor(0x000000FF, 0xFFFFFFFF, 1), 0xFFFFFFFF, "gradient ends exactly")
eq(Util.mixColor(0x000000FF, 0xFFFFFFFF, 0.5), 0x808080FF, "gradient midpoint rounds channels")
eq(Util.mixColor(0x000000FF, 0xFFFFFFFF, -1), 0x000000FF, "gradient clamps low input")
eq(Util.mixColor(0x000000FF, 0xFFFFFFFF, 2), 0xFFFFFFFF, "gradient clamps high input")
eq(Util.mixColor(nil, 0xFFFFFFFF, 0.5), nil, "gradient rejects missing colors")

eq(Util.priceLevel(0), 0, "relative price accepts zero")
eq(Util.priceLevel(50), 50, "relative price accepts midpoint")
eq(Util.priceLevel(100), 100, "relative price accepts hundred")
eq(Util.priceLevel("65.5"), 65.5, "relative price accepts numeric strings")
eq(Util.priceLevel(-1), nil, "relative price rejects below zero")
eq(Util.priceLevel(101), nil, "relative price rejects above hundred")
eq(Util.priceLevel("unknown"), nil, "relative price rejects unknown")
eq(Util.priceLevel({}), nil, "relative price rejects tables")
eq(Util.priceLevel(true), nil, "relative price rejects booleans")
eq(Util.priceLevel(0 / 0), nil, "relative price rejects NaN")
eq(Util.priceLevel(math.huge), nil, "relative price rejects infinity")

local priceAccent, priceBackground = Util.priceColors(0)
eq(priceAccent, 0xF87171FF, "zero uses the exact red accent")
eq(priceBackground, 0x3B151FFF, "zero uses the exact dark red background")
priceAccent, priceBackground = Util.priceColors(25)
eq(priceAccent, 0xFA984BFF, "25 interpolates red toward orange")
eq(priceBackground, 0x3B1D14FF, "25 interpolates the dark background")
priceAccent, priceBackground = Util.priceColors(50)
eq(priceAccent, 0xFBBF24FF, "50 uses the exact orange accent")
eq(priceBackground, 0x3B2508FF, "50 uses the exact dark orange background")
priceAccent, priceBackground = Util.priceColors(65)
eq(priceAccent, 0xBFC547FF, "65 interpolates orange toward green")
eq(priceBackground, 0x2B2C14FF, "65 produces the expected yellow-green background")
priceAccent, priceBackground = Util.priceColors(75)
eq(priceAccent, 0x98C95FFF, "75 interpolates orange toward green")
eq(priceBackground, 0x21301CFF, "75 interpolates the dark background")
priceAccent, priceBackground = Util.priceColors(100)
eq(priceAccent, 0x34D399FF, "100 uses the exact green accent")
eq(priceBackground, 0x063B2FFF, "100 uses the exact dark green background")
priceAccent, priceBackground = Util.priceColors(101)
eq(priceAccent, nil, "invalid score has no accent color")
eq(priceBackground, nil, "invalid score has no background color")

eq(Util.normalizeText(nil), nil, "missing locale stays nil")
eq(Util.normalizeText("Goedkoop"), "Goedkoop", "locale string normalization")
local localeTable = setmetatable({}, { __tostring = function() return "Goedkoop" end })
eq(Util.normalizeText(localeTable), "Goedkoop", "locale table normalization")

-- Fibonacci is an explicit type/spacing scale, not a reason to reduce the
-- established accessible minimum font sizes.
local fibonacci = { 1, 2, 3, 5, 8, 13, 21, 34, 55, 89, 144 }
for index = 1, #fibonacci do
    eq(Util.fibonacci(index), fibonacci[index], "fibonacci index " .. index)
end
eq(Util.fibonacci(0), nil, "fibonacci rejects zero")
eq(Util.fibonacci(12), nil, "fibonacci rejects out of range")
eq(Util.fibonacci(1.5), nil, "fibonacci rejects fractional index")
eq(Util.fibonacci("1"), nil, "fibonacci rejects string index")

local design = Util.design()
eq(design.cardInset, 3, "card inset uses Fibonacci spacing")
eq(design.accentWidth, 2, "accent width uses Fibonacci spacing")
eq(design.footerH, 24, "accessible footer height retained")
eq(design.space.lg, 13, "Fibonacci spacing token")
eq(design.space.display, 55, "Fibonacci display token")
eq(design.font.quadrantValue, 89, "Fibonacci quadrant value start")
eq(design.font.clock, 144, "Fibonacci clock start")
eq(design.font.clockFieldLabel, 21, "Fibonacci clock field label start")
eq(design.font.clockFieldValue, 55, "Fibonacci clock field value start")
eq(design.minFont.clockFieldLabel, 12, "clock field label minimum")
eq(design.minFont.clockFieldValue, 21, "clock field value minimum")

local legacyStarts = {
    quadrantLabel = 22,
    quadrantValue = 64,
    quadrantUnit = 20,
    clock = 120,
    wattsonLabel = 26,
    wattsonValue = 112,
    wattsonUnit = 34,
    energyLabel = 22,
    energyValue = 64,
    energyUnit = 22,
    energyClock = 32,
    energyTemperature = 26,
    balance = 28,
    footer = 18,
    fallback = 28,
    empty = 24,
}
local legacyMinimums = {
    quadrantLabel = 12,
    quadrantValue = 20,
    quadrantUnit = 12,
    clock = 48,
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
}

local function fitSizes(startSize, minSize)
    local sizes = {}
    local size = startSize
    local alignParity = (size % 2 ~= minSize % 2)
    while size and size >= minSize do
        sizes[#sizes + 1] = size
        size, alignParity = Util.nextFitSize(size, minSize, alignParity)
    end
    return sizes
end

for role, legacyStart in pairs(legacyStarts) do
    local startSize = design.font[role]
    local minSize = design.minFont[role]
    eq(minSize, legacyMinimums[role], role .. " accessibility minimum")
    ok(startSize >= legacyStart, role .. " starts at or above its legacy size")
    ok(contains(fibonacci, startSize), role .. " start is not Fibonacci")
    local sizes = fitSizes(startSize, minSize)
    eq(sizes[1], startSize, role .. " fitting starts at design size")
    eq(sizes[#sizes], minSize, role .. " fitting reaches its minimum")
    for candidate = legacyStart, minSize, -2 do
        ok(contains(sizes, candidate),
            role .. " loses legacy fitting candidate " .. candidate)
    end
    for index = 2, #sizes do
        ok(sizes[index] < sizes[index - 1], role .. " fitting does not descend")
    end
end
local noNextSize = Util.nextFitSize(20, 20, false)
eq(noNextSize, nil, "fitting stops at minimum")

-- The fitting loop jumps to an estimated size after one measurement so a
-- long value cannot render every ladder candidate (each candidate allocates
-- a full text surface on the Touch).
eq(Util.fitEstimate(89, 20, 1224, 107, 188, 100), 20,
    "fit estimate clamps an unfittable value to the minimum")
eq(Util.fitEstimate(89, 20, 200, 50, 188, 100), 83,
    "fit estimate scales down from the measurement")
eq(Util.fitEstimate(144, 48, 396, 173, 480, 200), 143,
    "fit estimate never exceeds the start size")
eq(Util.fitEstimate(89, 20, 100, 40, 188, 100), 88,
    "fit estimate stays below the start size when it already fits")
eq(Util.fitEstimate(89, 20, 0, 50, 188, 100), nil,
    "fit estimate rejects a zero width measurement")
eq(Util.fitEstimate(89, 20, nil, 50, 188, 100), nil,
    "fit estimate rejects a missing measurement")
eq(Util.fitEstimate(89, 20, 200, 50, 0, 100), nil,
    "fit estimate rejects an empty target rect")

-- SqueezePlay filledRectangle takes inclusive x1/y1/x2/y2 coordinates.
local rectangleCall = nil
local fakeSurface = {}
function fakeSurface:filledRectangle(x1, y1, x2, y2, color)
    rectangleCall = { x1, y1, x2, y2, color }
    return "filled"
end

eq(Util.fillRect(fakeSurface,
    { x = 12, y = 52, w = 224, h = 132 }, 0x101F33FF),
    "filled", "fillRect return value")
eq(rectangleCall[1], 12, "fillRect x1")
eq(rectangleCall[2], 52, "fillRect y1")
eq(rectangleCall[3], 235, "fillRect inclusive x2 uses width")
eq(rectangleCall[4], 183, "fillRect inclusive y2 uses height")
eq(rectangleCall[5], 0x101F33FF, "fillRect color")

Util.fillRect(fakeSurface, { x = 240, y = 0, w = 1, h = 248 }, 0x2A3240FF)
eq(rectangleCall[3], 240, "one-pixel divider x2")
eq(rectangleCall[4], 247, "one-pixel divider y2")

rectangleCall = nil
eq(Util.fillRect(fakeSurface, nil, 0xFFFFFFFF), nil, "nil rectangle ignored")
eq(rectangleCall, nil, "nil rectangle does not reach C API")
eq(Util.fillRect(fakeSurface, { x = 0, y = 0, w = 0, h = 10 }, 0xFFFFFFFF),
    nil, "zero width rectangle ignored")
eq(Util.fillRect(fakeSurface, { x = 0, y = 0, w = 10, h = -1 }, 0xFFFFFFFF),
    nil, "negative height rectangle ignored")
eq(Util.fillRect(fakeSurface, { x = 0, y = 0, w = nil, h = 10 }, 0xFFFFFFFF),
    nil, "malformed rectangle ignored")
eq(rectangleCall, nil, "invalid rectangles do not reach C API")

local gradientCalls = {}
local gradientSurface = {}
function gradientSurface:filledRectangle(x1, y1, x2, y2, color)
    gradientCalls[#gradientCalls + 1] = {
        x1 = x1, y1 = y1, x2 = x2, y2 = y2, color = color,
    }
    return "filled"
end

local verticalCalls = Util.fillGradient(gradientSurface,
    { x = 10, y = 20, w = 4, h = 4 }, 0x000000FF, 0xFFFFFFFF, 4, "v")
eq(verticalCalls, 4, "vertical gradient paints four strips")
eq(#gradientCalls, 4, "vertical gradient C API call count")
for index = 1, 4 do
    local call = gradientCalls[index]
    eq(call.x1, 10, "vertical gradient x1 " .. index)
    eq(call.x2, 13, "vertical gradient inclusive x2 " .. index)
    eq(call.y1, 19 + index, "vertical gradient contiguous y1 " .. index)
    eq(call.y2, call.y1, "vertical gradient one-pixel strip " .. index)
end
eq(gradientCalls[1].color, 0x000000FF, "vertical gradient first color")
eq(gradientCalls[2].color, 0x555555FF, "vertical gradient second color")
eq(gradientCalls[3].color, 0xAAAAAAFF, "vertical gradient third color")
eq(gradientCalls[4].color, 0xFFFFFFFF, "vertical gradient last color")

gradientCalls = {}
local horizontalCalls = Util.fillGradient(gradientSurface,
    { x = 5, y = 6, w = 3, h = 2 }, 0x000000FF, 0xFFFFFFFF, 3, "h")
eq(horizontalCalls, 3, "horizontal gradient paints three strips")
for index = 1, 3 do
    local call = gradientCalls[index]
    eq(call.x1, 4 + index, "horizontal gradient contiguous x1 " .. index)
    eq(call.x2, call.x1, "horizontal gradient one-pixel strip " .. index)
    eq(call.y1, 6, "horizontal gradient y1 " .. index)
    eq(call.y2, 7, "horizontal gradient inclusive y2 " .. index)
end

gradientCalls = {}
eq(Util.fillGradient(gradientSurface,
    { x = 0, y = 0, w = 2, h = 2 }, 0x000000FF, 0xFFFFFFFF, 8, "v"),
    2, "gradient skips strips smaller than one pixel")
eq(#gradientCalls, 2, "subpixel strips never reach C API")
gradientCalls = {}
eq(Util.fillGradient(gradientSurface,
    { x = 0, y = 0, w = 40, h = 1 }, 0x000000FF, 0xFFFFFFFF, 99, "h"),
    32, "gradient clamps excessive steps")
eq(#gradientCalls, 32, "gradient step clamp C API call count")
gradientCalls = {}
eq(Util.fillGradient(gradientSurface,
    { x = 0, y = 0, w = 2, h = 2 }, 0x000000FF, 0xFFFFFFFF, 2, "diagonal"),
    nil, "gradient rejects unknown direction")
eq(#gradientCalls, 0, "invalid gradient direction does not reach C API")
eq(Util.fillGradient(gradientSurface, nil,
    0x000000FF, 0xFFFFFFFF, 2, "v"), nil, "gradient rejects missing rectangle")

local inset = Util.insetRect({ x = 10, y = 20, w = 30, h = 40 }, 5)
eq(inset.x, 15, "inset x")
eq(inset.y, 25, "inset y")
eq(inset.w, 20, "inset width")
eq(inset.h, 30, "inset height")
local clamped = Util.insetRect({ x = 10, y = 20, w = 30, h = 40 }, 20)
eq(clamped.w, 0, "inset clamps width")
eq(clamped.h, 0, "inset clamps height")
local card = Util.cardRect({ x = 0, y = 0, w = 240, h = 124 })
eq(card.x, 3, "card x")
eq(card.y, 3, "card y")
eq(card.w, 234, "card width")
eq(card.h, 118, "card height")

local clockLayout = Util.clockLayout(480, 248)
eq(clockLayout.text.x, 0, "clock band x")
eq(clockLayout.text.y, 8, "clock band starts below the top accent")
eq(clockLayout.text.w, 480, "clock band keeps full width")
eq(clockLayout.text.h, 143, "clock band is capped at the Fibonacci mega height")
eq(clockLayout.topAccent.x, 21, "clock top accent x")
eq(clockLayout.topAccent.y, 3, "clock top accent y clears the digit band")
eq(clockLayout.topAccent.w, 55, "clock top accent width")
eq(clockLayout.topAccent.h, 3, "clock top accent height")
eq(clockLayout.bottomAccent.x, 404, "clock bottom accent x")
eq(clockLayout.bottomAccent.y, 240, "clock bottom accent y sits below the value row")

-- Without fields the legacy full-body rect and accent positions return.
local legacyClockLayout = Util.clockLayout(480, 200)
eq(legacyClockLayout.text.y, 0, "legacy clock text y")
eq(legacyClockLayout.text.h, 200, "legacy clock keeps full-body text height")
eq(legacyClockLayout.topAccent.y, 8, "legacy clock top accent y")
eq(legacyClockLayout.bottomAccent.y, 187, "legacy clock bottom accent y")

local clockField1 = Util.clockFieldRect(1, 480, 248)
eq(clockField1.rule.x, 21, "clock field 1 rule x")
eq(clockField1.rule.y, 156, "clock field rule clears the digit band")
eq(clockField1.rule.w, 212, "clock field 1 rule width")
eq(clockField1.rule.h, 2, "clock field rule height")
eq(clockField1.label.x, 21, "clock field 1 label x")
eq(clockField1.label.y, 159, "clock field label y")
eq(clockField1.label.w, 212, "clock field 1 label width")
eq(clockField1.label.h, 21, "clock field label height")
eq(clockField1.value.y, 180, "clock field value y")
eq(clockField1.value.h, 55, "clock field value uses the Fibonacci display height")
local clockField2 = Util.clockFieldRect(2, 480, 248)
eq(clockField2.label.x, 246, "clock field 2 x includes the Fibonacci gap")
eq(clockField2.label.w, 213, "clock field 2 fills the right margin")
eq(clockField2.value.y + clockField2.value.h, 235,
    "clock fields end above the bottom accent")
eq(clockLayout.text.y + clockLayout.text.h < clockField1.rule.y,
    true, "digit band clears the field rule")
eq(Util.clockFieldRect(3, 480, 248), nil, "clock rejects a third field")
eq(Util.clockFieldRect(1, 480, 223), nil, "small clock retains legacy rendering")
eq(Util.clockFieldRect(1, 100, 248), nil, "narrow clock retains legacy rendering")

local gauge1 = Util.wattsonGaugeRect(1, 480, 248)
eq(gauge1.x, 13, "Fibonacci gauge margin")
eq(gauge1.y, 214, "Fibonacci gauge y")
eq(gauge1.w, 84, "Fibonacci gauge segment width")
eq(gauge1.h, 21, "Fibonacci gauge height")
local gauge2 = Util.wattsonGaugeRect(2, 480, 248)
eq(gauge2.x, 105, "Fibonacci gauge gap")
local gauge5 = Util.wattsonGaugeRect(5, 480, 248)
eq(gauge5.x, 381, "Fibonacci gauge last x")
eq(gauge5.w, 86, "Fibonacci gauge fills right margin")
ok(gauge1.y >= 190, "gauge clears the legacy unit text")
eq(gauge5.x + gauge5.w, 467, "gauge right margin")
local smallGauge = Util.wattsonGaugeRect(1, 480, 216)
eq(smallGauge.x, 12, "small gauge retains legacy x")
eq(smallGauge.y, 186, "small gauge retains legacy y")
eq(smallGauge.h, 22, "small gauge retains legacy height")
local boundaryGauge = Util.wattsonGaugeRect(1, 480, 224)
eq(boundaryGauge.y, 190, "new gauge starts below legacy unit text")
eq(boundaryGauge.h, 21, "boundary gauge keeps Fibonacci height")

eq(Util.backgroundRgba("green"), 0x063B2FFF, "green background")
eq(Util.backgroundRgba("orange"), 0x3B2508FF, "orange background")
eq(Util.backgroundRgba("red"), 0x3B151FFF, "red background")
eq(Util.backgroundRgba("blue"), 0x0B2545FF, "wattson blue background")
eq(Util.backgroundRgba("cyan"), 0x083B4AFF, "wattson cyan background")
eq(Util.backgroundRgba("purple"), 0x251B4AFF, "wattson purple background")
eq(Util.backgroundRgba("magenta"), 0x3B1838FF, "wattson magenta background")
eq(Util.backgroundRgba(nil), 0x000000FF, "default background is black")
eq(Util.backgroundRgba("bogus"), 0x000000FF, "unknown background is black")

eq(Util.formatClock(0, 5), "00:05", "midnight 24-hour clock")
eq(Util.formatClock(14, 35), "14:35", "afternoon clock")
eq(Util.formatClock(23, 59), "23:59", "late clock without seconds")

local windowNow = os.time({ year = 2026, month = 12, day = 20, hour = 12, min = 0, sec = 0 })
local windowSameDay = os.time({ year = 2026, month = 12, day = 20, hour = 13, min = 30, sec = 0 })
eq(Util.formatWindowTime(windowSameDay, windowNow), os.date("%H:%M", windowSameDay),
    "window time uses Touch local time on the same day")
local windowNextDay = os.time({ year = 2026, month = 12, day = 21, hour = 1, min = 5, sec = 0 })
eq(Util.formatWindowTime(windowNextDay, windowNow), os.date("%d-%m %H:%M", windowNextDay),
    "window time includes the date on another day")
eq(Util.formatWindowTime(nil, windowNow), "", "missing window time is omitted")
eq(Util.formatWindowTime("bad", windowNow), "", "malformed window time is omitted")
eq(Util.formatWindowTime(1e100, windowNow), "", "extreme window time is omitted")

-- Execute the actual applet advice functions without loading Jive. This is a
-- Lua 5.1 source harness, not a second implementation of their logic.
local appletFile = assert(io.open("radio-applet/HAQuadrant/HAQuadrantApplet.lua", "r"))
local appletSource = appletFile:read("*a")
appletFile:close()
local adviceBlock = appletSource:match("(local function localeText.-)\nfunction _drawCell")
assert(adviceBlock, "could not isolate applet advice functions")
local adviceFactory = assert(loadstring(adviceBlock .. "\nreturn localeText, adviceText\n"))
setfenv(adviceFactory, {
    Util = Util,
    pcall = pcall,
    tonumber = tonumber,
    tostring = tostring,
    math = math,
    type = type,
})
local localeText, adviceText = adviceFactory()
local fakeSelf = {}
function fakeSelf:string(token, ...)
    return nil
end
local missingValue, missingUnit = adviceText(fakeSelf,
    { advice = "cheap", minutes = 45, unit = "nog 45 min" })
eq(missingValue, nil, "missing status locale preserves nil")
eq(missingUnit, nil, "missing status locale preserves fallback unit")

function fakeSelf:string(token, ...)
    local args = { ... }
    if token == "HA_QUADRANT_PRICE_CHEAP" then
        return "Goedkoop"
    end
    if token == "HA_QUADRANT_PRICE_REMAINING" then
        return string.format("nog %d min", args[1])
    end
    return nil
end
local cheapValue, cheapUnit = adviceText(fakeSelf,
    { advice = "cheap", minutes = 45, unit = "nog 45 min" })
eq(cheapValue, "Goedkoop", "advice uses localized cheap status")
eq(cheapUnit, "nog 45 min", "advice uses localized remaining minutes")

function fakeSelf:string(token, ...)
    local args = { ... }
    if token == "HA_QUADRANT_PRICE_CHEAP" then
        return "Goedkoop"
    end
    if token == "HA_QUADRANT_PRICE_REMAINING" then
        return string.format("nog %d min", args[1])
    end
    if token == "HA_QUADRANT_PRICE_UNTIL_TIME" then
        return string.format("tot %s", args[1])
    end
    return nil
end
local cheapValueWithStart, cheapUnitWithStart = adviceText(fakeSelf, {
    advice = "cheap", minutes = 45, unit = "nog 45 min",
    window_start = os.time() + 3600,
})
eq(cheapValueWithStart, "Goedkoop", "cheap status does not need a start boundary")
eq(cheapUnitWithStart, "nog 45 min", "cheap advice never uses its start as the end")

function fakeSelf:string(token, ...)
    local args = { ... }
    if token == "HA_QUADRANT_PRICE_EXPENSIVE" then
        return "Duur"
    end
    if token == "HA_QUADRANT_PRICE_UNTIL" then
        return string.format("over %d min", args[1])
    end
    if token == "HA_QUADRANT_PRICE_FROM" then
        return string.format("vanaf %s", args[1])
    end
    return nil
end
local adviceBoundary = os.time() + 3600
local expensiveValue, expensiveUnit = adviceText(fakeSelf, {
    advice = "expensive", minutes = 30, unit = "over 30 min",
    window_start = adviceBoundary,
})
eq(expensiveValue, "Duur", "advice uses localized expensive status")
eq(expensiveUnit, "over 30 min · vanaf " .. Util.formatWindowTime(adviceBoundary),
    "advice adds localized boundary time")

function fakeSelf:string(token, ...)
    if token == "HA_QUADRANT_PRICE_CHEAP" then
        return "Goedkoop"
    end
    return nil
end
local fallbackValue, fallbackUnit = adviceText(fakeSelf,
    { advice = "cheap", minutes = 45, unit = "nog 45 min" })
eq(fallbackValue, "Goedkoop", "status survives a missing unit locale")
eq(fallbackUnit, "nog 45 min", "missing unit locale uses readable Dutch plugin fallback")

-- Execute the real quadrant card renderer with a recording surface. This
-- verifies price-driven backgrounds without loading Jive or duplicating the
-- drawing logic in the test.
local cellBlock = appletSource:match("(local function fillSemanticGradient.-)\nfunction _drawClock")
assert(cellBlock, "could not isolate applet quadrant card functions")
local cellFactory = assert(loadstring(cellBlock ..
    "\nreturn _drawCell, priceBackgroundColor\n"))
setfenv(cellFactory, {
    Util = Util,
    DESIGN = Util.design(),
    FONT_REG = "fonts/FreeSans.ttf",
    FONT_BOLD = "fonts/FreeSansBold.ttf",
    pcall = pcall,
    tonumber = tonumber,
    tostring = tostring,
    type = type,
    math = math,
    isOk = function(value)
        return value == true or value == 1 or value == "1"
    end,
})
local drawCell, priceBackgroundColor = cellFactory()
local cellSelf = {}
function cellSelf:_drawFitted(...)
end
function cellSelf:string(...)
    return nil
end
local function surfaceRecorder()
    local calls = {}
    local surf = {}
    function surf:filledRectangle(x1, y1, x2, y2, color)
        calls[#calls + 1] = {
            x1 = x1, y1 = y1, x2 = x2, y2 = y2, color = color,
        }
    end
    return surf, calls
end
local function callsInclude(calls, color)
    for index = 1, #calls do
        if calls[index].color == color then
            return true
        end
    end
    return false
end
local cardRect = { x = 0, y = 0, w = 240, h = 124 }
local priceCells = {
    {
        label = "Stroom", value = "Goedkoop", unit = "nog 45 min",
        ok = 1, color = "green", advice = "cheap", minutes = 45,
    },
    { label = "Actief tarief", value = "Normaal", unit = "", ok = 1, color = "blue" },
}
eq(priceBackgroundColor(priceCells), "green", "valid cheap advice supplies the screen color")
local cardSurf, cardCalls = surfaceRecorder()
drawCell(cellSelf, cardSurf, priceCells[2], cardRect, priceBackgroundColor(priceCells))
ok(callsInclude(cardCalls, Util.backgroundRgba("green")),
    "price advice paints every quadrant card green")

priceCells[1].value = "Duur"
priceCells[1].advice = "expensive"
priceCells[1].color = "orange"
eq(priceBackgroundColor(priceCells), "orange", "medium price advice supplies orange")
cardSurf, cardCalls = surfaceRecorder()
drawCell(cellSelf, cardSurf, priceCells[2], cardRect, priceBackgroundColor(priceCells))
ok(callsInclude(cardCalls, Util.backgroundRgba("orange")),
    "medium price advice paints quadrant cards orange")

eq(priceBackgroundColor({ priceCells[2] }), nil,
    "a screen without advice has no shared price color")
cardSurf, cardCalls = surfaceRecorder()
drawCell(cellSelf, cardSurf, priceCells[2], cardRect, nil)
ok(callsInclude(cardCalls, Util.backgroundRgba("blue")),
    "without advice a valid cell keeps its own semantic background")

priceAccent, priceBackground = Util.priceColors(25)
cardSurf, cardCalls = surfaceRecorder()
drawCell(cellSelf, cardSurf, priceCells[2], cardRect, priceBackground)
ok(callsInclude(cardCalls, 0x3B1D14FF),
    "a numeric relative price paints the exact interpolated card background")
ok(not callsInclude(cardCalls, Util.backgroundRgba("blue")),
    "numeric relative price overrides the cell's own background")

eq(priceBackgroundColor({ { advice = "cheap", ok = 0, color = "green" } }), nil,
    "stale advice cannot invent a screen color")
cardSurf, cardCalls = surfaceRecorder()
drawCell(cellSelf, cardSurf,
    { label = "Missing", value = "--", unit = "", ok = 0 }, cardRect, nil)
ok(not callsInclude(cardCalls, Util.backgroundRgba("green")),
    "missing cells do not invent a price background")
ok(callsInclude(cardCalls, Util.defaultColor("panel")),
    "missing cells retain the black card fallback")

local warningTextCalls = {}
function cellSelf:_drawFitted(...)
    warningTextCalls[#warningTextCalls + 1] = { ... }
end
local warningCell = {
    label = "Kosten nu", value = "0,58",
    unit = "EUR/uur · Duur zo doorgaan",
    ok = 1, color = "red", cost_warning = 1,
}
cardSurf, cardCalls = surfaceRecorder()
drawCell(cellSelf, cardSurf, warningCell, cardRect, nil)
eq(#warningTextCalls, 3, "warning cell keeps label, value and unit text roles")
eq(warningTextCalls[2][2], "0,58", "warning keeps the Dutch decimal comma in the value")
eq(warningTextCalls[3][2], "EUR/uur · Duur zo doorgaan",
    "warning keeps the complete Dutch continuation text")
eq(warningTextCalls[3][3], Util.colorRgba("red"),
    "warning unit uses the high-contrast red semantic color")
eq(warningTextCalls[3][5], "fonts/FreeSansBold.ttf",
    "warning unit uses the bold font without changing its rectangle")
warningTextCalls = {}
warningCell.cost_warning = 0
drawCell(cellSelf, cardSurf, warningCell, cardRect, nil)
eq(warningTextCalls[3][3], Util.defaultColor("label"),
    "zero warning metadata retains the normal unit color")
eq(warningTextCalls[3][5], "fonts/FreeSans.ttf",
    "zero warning metadata retains the regular unit font")

-- Execute the real additive clock-field renderer with a recording surface.
-- The legacy _drawClock function is not part of this harness or modified.
local clockFieldBlock = appletSource:match(
    "(local function valueColorForCell.-)\nfunction _drawWattson")
assert(clockFieldBlock, "could not isolate applet clock field functions")
local clockFieldFactory = assert(loadstring(clockFieldBlock ..
    "\nreturn _drawClockFields\n"))
setfenv(clockFieldFactory, {
    Util = Util,
    DESIGN = Util.design(),
    FONT_REG = "fonts/FreeSans.ttf",
    FONT_BOLD = "fonts/FreeSansBold.ttf",
    tostring = tostring,
    type = type,
    isOk = function(value)
        return value == true or value == 1 or value == "1"
    end,
})
local drawClockFields = clockFieldFactory()
local clockTextCalls = {}
local clockSelf = {}
function clockSelf:_drawFitted(surf, text, color, rect, font, startSize, minSize)
    clockTextCalls[#clockTextCalls + 1] = {
        text = text, color = color, rect = rect,
        font = font, startSize = startSize, minSize = minSize,
    }
end
local clockSurf, clockRectCalls = surfaceRecorder()
drawClockFields(clockSelf, clockSurf, {
    { label = "Huidig verbruik", value = "680", unit = "W", ok = 1 },
    { label = "Huidige zonneopbrengst", value = "3200", unit = "W", ok = 1 },
}, 480, 248)
eq(#clockTextCalls, 4, "two clock fields draw two labels and two values")
eq(clockTextCalls[1].text, "Huidig verbruik", "clock usage label renders")
eq(clockTextCalls[2].text, "680 W", "clock usage value includes watts")
eq(clockTextCalls[3].text, "Huidige zonneopbrengst", "clock solar label renders")
eq(clockTextCalls[4].text, "3200 W", "clock solar value includes watts")
eq(clockTextCalls[2].rect.y, 180, "clock value uses the display-height lower row")
eq(clockTextCalls[2].rect.h, 55, "clock value row uses the Fibonacci display height")
eq(clockTextCalls[2].startSize, 55, "clock value starts at the Fibonacci display size")
eq(clockTextCalls[2].minSize, 21, "clock value keeps a readable Fibonacci minimum")
eq(clockTextCalls[1].startSize, 21, "clock label keeps its Fibonacci start")
eq(clockTextCalls[2].font, "fonts/FreeSansBold.ttf", "clock values stay bold")
eq(#clockRectCalls, 2, "each clock field has one subtle rule")
clockTextCalls = {}
clockSurf, clockRectCalls = surfaceRecorder()
drawClockFields(clockSelf, clockSurf, {
    { label = "Huidig verbruik", value = "--", unit = "W", ok = 0 },
    { label = "Huidige zonneopbrengst", value = "--", unit = "W", ok = 0 },
}, 480, 248)
eq(clockTextCalls[2].text, "-- W", "missing usage retains the documented fallback")
eq(clockTextCalls[4].text, "-- W", "missing solar retains the documented fallback")
eq(clockTextCalls[2].color, Util.defaultColor("stale"), "missing clock values use stale color")
clockTextCalls = {}
clockSurf, clockRectCalls = surfaceRecorder()
drawClockFields(clockSelf, clockSurf, {}, 480, 248)
eq(#clockTextCalls, 0, "legacy clock without cells draws no fields")
eq(#clockRectCalls, 0, "legacy clock without cells draws no field rules")
drawClockFields(clockSelf, clockSurf, {
    { label = "Huidig verbruik", value = "680", unit = "W", ok = 1 },
}, 480, 223)
eq(#clockTextCalls, 0, "small-height clock keeps its legacy rendering")

-- Body area 480x248 (272 minus 24 footer). These legacy geometry contracts
-- intentionally remain unchanged while cards and accents are additive.
local q1 = Util.quadrantRect(1, 480, 248)
eq(q1.x, 0, "q1 x")
eq(q1.y, 0, "q1 y")
eq(q1.w, 240, "q1 w")
eq(q1.h, 124, "q1 h")
local q2 = Util.quadrantRect(2, 480, 248)
eq(q2.x, 240, "q2 x")
eq(q2.y, 0, "q2 y")
local q3 = Util.quadrantRect(3, 480, 248)
eq(q3.x, 0, "q3 x")
eq(q3.y, 124, "q3 y")
local q4 = Util.quadrantRect(4, 480, 248)
eq(q4.x, 240, "q4 x")
eq(q4.y, 124, "q4 y")
eq(q4.w, 240, "q4 w")
eq(q4.h, 124, "q4 h")

local segment1 = Util.wattsonSegmentRect(1, 480, 248)
eq(segment1.x, 12, "wattson segment 1 x")
eq(segment1.y, 218, "wattson segment y")
eq(segment1.w, 86, "wattson segment 1 w")
eq(segment1.h, 22, "wattson segment h")
local segment5 = Util.wattsonSegmentRect(5, 480, 248)
eq(segment5.x, 380, "wattson segment 5 x")
eq(segment5.w, 88, "wattson segment 5 fills right margin")

local energy = Util.energyLayout(480, 272)
eq(energy.footerH, 24, "energy footer height")
eq(energy.tile1.x, 12, "energy tile 1 x")
eq(energy.tile1.y, 52, "energy tile y")
eq(energy.tile1.w, 224, "energy tile 1 w")
eq(energy.tile1.h, 132, "energy tile h")
eq(energy.tile2.x, 244, "energy tile gap")
eq(energy.tile2.w, 224, "energy tile 2 w")
eq(energy.balance.y, 192, "energy balance y")
eq(energy.balance.h, 44, "energy balance h")
eq(energy.temperature.x, 320, "energy temperature x")

eq(Util.cellText({ value = "0,52", unit = "EUR", label = "Stroom" }, true),
    "Stroom  0,52 EUR", "energy balance text preserves the Dutch decimal comma")
eq(Util.cellText({ value = "20,5", unit = "C" }, false),
    "20,5 C", "energy temperature text preserves the Dutch decimal comma")
eq(Util.cellText(nil, false), "", "missing energy cell text")
eq(Util.cellText("malformed", false), "", "malformed energy cell text")

eq(Util.nextScreenIndex(1, 3), 2, "next 1 to 2")
eq(Util.nextScreenIndex(3, 3), 1, "wrap 3 to 1")
eq(Util.nextScreenIndex(1, 1), 1, "single screen")

eq(Util.remainingSeconds(10, 0), 10, "remaining at start")
eq(Util.remainingSeconds(10, 4500), 6, "remaining after 4.5s")
eq(Util.remainingSeconds(10, 15000), 0, "remaining clamped at 0")
eq(Util.remainingSeconds(nil, 0), 10, "remaining defaults a missing rotation")
eq(Util.remainingSeconds(nil, 4500), 6, "remaining defaults with elapsed time")
eq(Util.remainingSeconds(10, nil), 10, "remaining defaults missing elapsed")

eq(Util.clampRotation(10), 10, "rotation ok")
eq(Util.clampRotation(1), 3, "rotation min")
eq(Util.clampRotation(999), 300, "rotation max")
eq(Util.clampRotation(nil), 10, "rotation default")

print("All HAQuadrantUtil tests passed")
