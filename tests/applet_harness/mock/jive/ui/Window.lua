-- Mock of jive.ui.Window: callable constructor plus class constants.
-- Fidelity: show() fires EVENT_WINDOW_PUSH then EVENT_WINDOW_ACTIVE;
-- hide() fires EVENT_WINDOW_POP then EVENT_WINDOW_INACTIVE (the real
-- framework dispatches these through the event queue; here synchronously).
local Window = {
    transitionNone = 0,
    transitionFadeIn = 1,
    transitionFadeOut = 2,
}

local instances = {}

local function fire(w, eventType)
    local fn = w.listeners[eventType]
    if fn then
        fn({ getType = function() return eventType end })
    end
end

function Window.new(name)
    local w = {
        name = name,
        listeners = {},
        widgets = {},
        shown = false,
        hidden = false,
        isScreensaver = false,
        allowScreensaver = true,
    }
    function w:setAllowScreensaver(v) self.allowScreensaver = v end
    function w:setShowFrameworkWidgets(v) self.showFrameworkWidgets = v end
    function w:addWidget(widget) table.insert(self.widgets, widget) end
    function w:addListener(event, fn) self.listeners[event] = fn end
    function w:show(transition)
        self.shown = true
        self.hidden = false
        self.transition = transition
        fire(self, 40) -- EVENT_WINDOW_PUSH
        fire(self, 42) -- EVENT_WINDOW_ACTIVE
    end
    function w:hide(transition)
        self.hidden = true
        self.shown = false
        fire(self, 41) -- EVENT_WINDOW_POP
        fire(self, 43) -- EVENT_WINDOW_INACTIVE
    end
    function w:setIsScreensaver(v) self.isScreensaver = v end
    function w:ignoreAllInputExcept() end
    function w:removeDefaultActionListeners() end
    table.insert(instances, w)
    return w
end

setmetatable(Window, { __call = function(_, name) return Window.new(name) end })

Window.instances = instances

return Window
