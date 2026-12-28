-- Mock of jive.ui.Surface. drawText estimates text metrics so the fitting
-- ladder behaves realistically; filledRectangle just records calls.
-- stats.drawText counts text-surface allocations: on the Touch each one is a
-- real freetype render, so the fitting loop must keep this number small.
local Surface = {}

Surface.stats = { drawText = 0 }

function Surface:drawText(font, color, text)
    Surface.stats.drawText = Surface.stats.drawText + 1
    text = tostring(text)
    local size = font and font.size or 16
    local w = math.floor(#text * size * 0.55 + 0.5)
    local h = math.floor(size * 1.2 + 0.5)
    local ts = { w = w, h = h, text = text }
    function ts:getSize() return self.w, self.h end
    function ts:blit(surf, x, y) self.blitTo = surf; self.blitX = x; self.blitY = y end
    return ts
end

function Surface.newScreen(w, h)
    local s = { w = w or 480, h = h or 272, rects = 0 }
    function s:getSize() return self.w, self.h end
    function s:filledRectangle(x1, y1, x2, y2, color)
        self.rects = self.rects + 1
        if x2 < x1 or y2 < y1 then
            error("negative rectangle " .. tostring(x1) .. "," .. tostring(y1) .. " " .. tostring(x2) .. "," .. tostring(y2))
        end
    end
    return s
end

return Surface
