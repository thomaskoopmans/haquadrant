-- Mock of jive.ui.Canvas: callable constructor, reDraw fires the paint callback.
local Canvas = {}

function Canvas.new(name, paintFn)
    local c = { name = name, paintFn = paintFn, redraws = 0 }
    function c:reDraw()
        self.redraws = self.redraws + 1
        if self.paintFn then
            self.paintFn(_G.__screenSurface)
        end
    end
    return c
end

setmetatable(Canvas, { __call = function(_, name, fn) return Canvas.new(name, fn) end })

return Canvas
