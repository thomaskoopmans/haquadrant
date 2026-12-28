-- Mock of jive.ui.Framework. `constants` is a function so that
-- module(..., Framework.constants) imports the constants, as in real jive.
local Framework = {
    windowStack = { [1] = { canActivateScreensaver = function() return true end } },
    now = 0,
}

local C = {
    EVENT_UNUSED = 0, EVENT_CONSUME = 1, EVENT_QUIT = 2,
    EVENT_SCROLL = 10, ACTION = 11, EVENT_ACTION = 12,
    EVENT_KEY_DOWN = 20, EVENT_KEY_UP = 21, EVENT_KEY_PRESS = 22, EVENT_KEY_HOLD = 23,
    EVENT_MOUSE_DOWN = 30, EVENT_MOUSE_UP = 31, EVENT_MOUSE_PRESS = 32,
    EVENT_MOUSE_HOLD = 33, EVENT_MOUSE_MOVE = 34, EVENT_MOUSE_DRAG = 35,
    EVENT_WINDOW_PUSH = 40, EVENT_WINDOW_POP = 41, EVENT_WINDOW_ACTIVE = 42,
    EVENT_WINDOW_INACTIVE = 43, EVENT_WINDOW_RESIZE = 44,
    EVENT_IR_ALL = 50, EVENT_KEY_ALL = 51, EVENT_MOUSE_ALL = 52, EVENT_MOTION = 53,
}

function Framework.constants(module)
    for k, v in pairs(C) do
        module[k] = v
    end
end

function Framework:getTicks()
    return self.now
end

function Framework:getScreenSize()
    return 480, 272
end

function Framework:reDraw() end

return Framework
