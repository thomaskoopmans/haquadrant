package.path = "./radio-applet/?.lua;" .. package.path
local Util = require("HAQuadrant.HAQuadrantUtil")

local function eq(actual, expected, msg)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s",
            msg, tostring(expected), tostring(actual)), 2)
    end
end

eq(Util.colorRgba("green"), 0x00CC00FF, "green rgba")
eq(Util.colorRgba("orange"), 0xFFA500FF, "orange rgba")
eq(Util.colorRgba("red"), 0xCC0000FF, "red rgba")
eq(Util.colorRgba(nil), nil, "nil color")
eq(Util.colorRgba("bogus"), nil, "unknown color")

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

eq(Util.backgroundRgba("green"), 0x004D26FF, "green background")
eq(Util.backgroundRgba("orange"), 0x7A3E00FF, "orange background")
eq(Util.backgroundRgba("red"), 0x5A0E0EFF, "red background")
eq(Util.backgroundRgba("blue"), 0x062B5AFF, "wattson blue background")
eq(Util.backgroundRgba("cyan"), 0x00505AFF, "wattson cyan background")
eq(Util.backgroundRgba("purple"), 0x3B1657FF, "wattson purple background")
eq(Util.backgroundRgba("magenta"), 0x5A1245FF, "wattson magenta background")
eq(Util.backgroundRgba(nil), 0x0A0C10FF, "default background")

eq(Util.formatClock(0, 5), "00:05", "midnight 24-hour clock")
eq(Util.formatClock(14, 35), "14:35", "afternoon clock")
eq(Util.formatClock(23, 59), "23:59", "late clock without seconds")

-- Body area 480x248 (272 minus 24 footer)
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

eq(Util.cellText({ value = "0.52", unit = "EUR", label = "Stroom" }, true),
    "Stroom  0.52 EUR", "energy balance text")
eq(Util.cellText({ value = "20.5", unit = "C" }, false),
    "20.5 C", "energy temperature text")
eq(Util.cellText(nil, false), "", "missing energy cell text")

eq(Util.nextScreenIndex(1, 3), 2, "next 1 to 2")
eq(Util.nextScreenIndex(3, 3), 1, "wrap 3 to 1")
eq(Util.nextScreenIndex(1, 1), 1, "single screen")

eq(Util.remainingSeconds(10, 0), 10, "remaining at start")
eq(Util.remainingSeconds(10, 4500), 6, "remaining after 4.5s")
eq(Util.remainingSeconds(10, 15000), 0, "remaining clamped at 0")

eq(Util.clampRotation(10), 10, "rotation ok")
eq(Util.clampRotation(1), 3, "rotation min")
eq(Util.clampRotation(999), 300, "rotation max")
eq(Util.clampRotation(nil), 10, "rotation default")

print("All HAQuadrantUtil tests passed")
