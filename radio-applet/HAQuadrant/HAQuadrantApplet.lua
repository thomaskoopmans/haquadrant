-- HAQuadrant: four large-screen Home Assistant layouts for Squeezebox Touch
-- (fab4, 480x272) and other Jive/SqueezePlay players.
-- Values come from the HAQuadrant LMS plugin over JSON-RPC. All sensor data
-- lives in RAM only; nothing is written to flash.

local oo        = require("loop.simple")
local os        = require("os")
local math      = require("math")
local string    = require("string")
local pcall     = pcall
local tonumber  = tonumber
local tostring  = tostring
local type      = type

local Applet    = require("jive.Applet")
local Framework = require("jive.ui.Framework")
local Window    = require("jive.ui.Window")
local Canvas    = require("jive.ui.Canvas")
local Surface   = require("jive.ui.Surface")
local Font      = require("jive.ui.Font")
local Timer     = require("jive.ui.Timer")
local Util      = require("applets.HAQuadrant.HAQuadrantUtil")

local appletManager = appletManager
local jnt           = jnt

module(..., Framework.constants)
oo.class(_M, Applet)

local FONT_BOLD = "fonts/FreeSansBold.ttf"
local FONT_REG  = "fonts/FreeSans.ttf"
local POLL_MS   = 60000
local FOOTER_H  = 24

local function isOk(v)
    -- JSON numbers decode to Lua numbers, and 0 is truthy in Lua
    return v == true or v == 1 or v == "1"
end

function openScreensaver(self)
    if self.window then
        return
    end

    self.screens      = {}
    self.screenIndex  = 1
    self.rotation     = 10
    self.mode         = ""
    self.clockBackground = nil
    self.lastSwitchMs = Framework:getTicks()
    self.reqSeq       = 0
    self.fonts        = {}

    local screenW, screenH = Framework:getScreenSize()
    self.screenW = screenW or 480
    self.screenH = screenH or 272

    local window = Window("window")
    window:setAllowScreensaver(false)
    window:setShowFrameworkWidgets(false)

    self.canvas = Canvas("haquadrant_canvas", function(screen)
        local ok, err = pcall(function()
            self:_drawOnScreen(screen)
        end)
        if not ok and log then
            log:warn("HAQuadrant draw error: ", err)
        end
    end)
    window:addWidget(self.canvas)

    if EVENT_WINDOW_POP then
        window:addListener(EVENT_WINDOW_POP, function()
            self:_cleanup()
            return EVENT_UNUSED
        end)
    end
    if EVENT_WINDOW_INACTIVE then
        window:addListener(EVENT_WINDOW_INACTIVE, function()
            self:_stopTimers()
            return EVENT_UNUSED
        end)
    end
    if EVENT_WINDOW_ACTIVE then
        window:addListener(EVENT_WINDOW_ACTIVE, function()
            self:_startTimers()
            self:_fetchFromServer()
            return EVENT_UNUSED
        end)
    end
    if EVENT_WINDOW_RESIZE then
        window:addListener(EVENT_WINDOW_RESIZE, function()
            self:_requestRedraw()
            return EVENT_UNUSED
        end)
    end
    if EVENT_MOUSE_PRESS then
        window:addListener(EVENT_MOUSE_PRESS, function()
            self:closeScreensaver()
            return EVENT_CONSUME
        end)
    elseif EVENT_MOUSE_DOWN then
        window:addListener(EVENT_MOUSE_DOWN, function()
            self:closeScreensaver()
            return EVENT_CONSUME
        end)
    end

    local manager = appletManager:getAppletInstance("ScreenSavers")
    if manager then
        manager:screensaverWindow(window, true, nil, nil, "HAQuadrant")
    end

    self.window = window
    self:_startTimers()
    self:_fetchFromServer()

    if jnt then
        jnt:subscribe(self)
    end

    window:show(Window.transitionFadeIn)
    self:_requestRedraw()
end

function closeScreensaver(self)
    if self.window then
        self.window:hide(Window.transitionFadeOut)
    end
    self:_cleanup()
end

function notify_serverConnected(self, server)
    if self.window then
        self:_fetchFromServer()
    end
end

function _resolveServerAndPlayer(self)
    local player = appletManager:getCurrentPlayer()
    if not player then
        return nil, nil, nil
    end
    local okServer, server = pcall(function() return player:getServer() end)
    local okId, playerId   = pcall(function() return player:getId() end)
    return (okServer and server) or nil, player, (okId and playerId) or nil
end

function _fetchFromServer(self)
    if not self.window then
        return
    end

    local server, player, playerId = self:_resolveServerAndPlayer()
    if not server then
        self.screens = {}
        self:_requestRedraw()
        return
    end

    self.reqSeq = (self.reqSeq or 0) + 1
    local token = self.reqSeq

    pcall(function()
        server:request(
            function(chunk, err)
                if not self.window or token ~= self.reqSeq then
                    return
                end
                if err or not chunk or not chunk.data then
                    self.screens = {}
                    self:_requestRedraw()
                    return
                end
                local data = chunk.data
                self.screens = (type(data.screens) == "table") and data.screens or {}
                self.rotation = Util.clampRotation(data.rotation)
                self.mode = tostring(data.mode or "")
                self.clockBackground = (type(data.clock_background) == "string")
                    and data.clock_background or nil
                if self.screenIndex > #self.screens then
                    self.screenIndex = 1
                end
                self.lastSwitchMs = Framework:getTicks()
                self:_requestRedraw()
            end,
            playerId or "",
            { "haquadrant", "screens" }
        )
    end)
end

function _startTimers(self)
    self:_stopTimers()

    self.tickTimer = Timer(1000, function()
        self:_onTick()
    end)
    self.tickTimer:start()

    self.pollTimer = Timer(POLL_MS, function()
        self:_fetchFromServer()
    end)
    self.pollTimer:start()
end

function _stopTimers(self)
    if self.tickTimer then
        self.tickTimer:stop()
        self.tickTimer = nil
    end
    if self.pollTimer then
        self.pollTimer:stop()
        self.pollTimer = nil
    end
end

function _onTick(self)
    if not self.window then
        return
    end
    local now = Framework:getTicks()
    local elapsed = now - (self.lastSwitchMs or now)
    if elapsed >= self.rotation * 1000 then
        self.screenIndex = Util.nextScreenIndex(self.screenIndex, #(self.screens or {}))
        self.lastSwitchMs = now
    end
    self:_requestRedraw()
end

function _cleanup(self)
    self:_stopTimers()
    if jnt then
        jnt:unsubscribe(self)
    end
    self.window      = nil
    self.canvas      = nil
    self.screens     = nil
    self.fonts       = nil
    self.clockBackground = nil
    self.reqSeq      = nil
end

function _requestRedraw(self)
    if self.canvas then
        self.canvas:reDraw()
        -- The canvas has no skin size on some players (e.g. Touch), so mark
        -- the whole screen dirty instead.
        if Framework.reDraw then
            pcall(function() Framework:reDraw(nil) end)
        end
    end
end

function _getFont(self, path, size)
    self.fonts = self.fonts or {}
    local key = path .. ":" .. tostring(size)
    if self.fonts[key] == nil then
        local ok, f = pcall(function() return Font:load(path, size) end)
        if not ok or not f then
            local okFb, fb = pcall(function() return Font:load(FONT_BOLD, size) end)
            f = (okFb and fb) or nil
        end
        self.fonts[key] = f or false
    end
    return self.fonts[key] or nil
end

-- Draw text centered inside rect, shrinking the font until it fits.
function _drawFitted(self, surf, text, color, rect, fontPath, startSize, minSize, align)
    if not text then
        return
    end
    text = tostring(text)
    if text == "" then
        return
    end
    local size = startSize
    while size >= minSize do
        local font = self:_getFont(fontPath, size)
        if font then
            local textSurf = Surface:drawText(font, color, text)
            if textSurf then
                local tw, th = textSurf:getSize()
                if tw <= rect.w and th <= rect.h then
                    local x = rect.x + math.floor((rect.w - tw) / 2)
                    if align == "left" then
                        x = rect.x
                    elseif align == "right" then
                        x = rect.x + rect.w - tw
                    end
                    textSurf:blit(
                        surf,
                        x,
                        rect.y + math.floor((rect.h - th) / 2)
                    )
                    return
                end
            end
        end
        size = size - 2
    end
end

function _drawCell(self, surf, cell, rect)
    local ok = isOk(cell.ok)
    local valueColor = Util.defaultColor("stale")
    if ok then
        valueColor = Util.colorRgba(cell.color) or Util.defaultColor("value")
    end

    local label = tostring(cell.label or "")
    local value = tostring(cell.value or "--")
    local unit  = tostring(cell.unit or "")

    local pad = 6
    local inner = {
        x = rect.x + pad,
        y = rect.y + pad,
        w = rect.w - 2 * pad,
        h = rect.h - 2 * pad,
    }

    local labelH = math.floor(inner.h * 0.22)
    local unitH  = math.floor(inner.h * 0.18)
    local valueH = inner.h - labelH - unitH

    self:_drawFitted(surf, label, Util.defaultColor("label"),
        { x = inner.x, y = inner.y, w = inner.w, h = labelH },
        FONT_REG, 22, 12)

    self:_drawFitted(surf, value, valueColor,
        { x = inner.x, y = inner.y + labelH, w = inner.w, h = valueH },
        FONT_BOLD, 64, 20)

    if unit ~= "" then
        self:_drawFitted(surf, unit, Util.defaultColor("label"),
            { x = inner.x, y = inner.y + labelH + valueH, w = inner.w, h = unitH },
            FONT_REG, 20, 12)
    end
end

function _drawClock(self, surf, w, h)
    local t = os.date("*t")
    -- os.date gives a 24-hour hour value; use minutes only, never seconds.
    local text = Util.formatClock(t.hour, t.min)
    self:_drawFitted(surf, text, Util.defaultColor("clockText"),
        { x = 0, y = 0, w = w, h = h }, FONT_BOLD, 120, 48)
end

local function valueColorForCell(cell)
    if isOk(cell and cell.ok) then
        return Util.defaultColor("value")
    end
    return Util.defaultColor("stale")
end

function _drawWattson(self, surf, cell, w, bodyH)
    if type(cell) ~= "table" then
        self:_drawFitted(surf, self:string("HA_QUADRANT_WATTSUN_CONFIG"),
            Util.defaultColor("energyLabel"),
            { x = 12, y = 80, w = w - 24, h = 60 }, FONT_BOLD, 28, 20)
        return
    end

    self:_drawFitted(surf, tostring(cell.label or ""),
        Util.defaultColor("energyLabel"),
        { x = 12, y = 6, w = w - 24, h = 28 }, FONT_REG, 26, 18)
    self:_drawFitted(surf, tostring(cell.value or "--"),
        valueColorForCell(cell),
        { x = 12, y = 36, w = w - 24, h = 110 }, FONT_BOLD, 112, 64)
    self:_drawFitted(surf, tostring(cell.unit or ""),
        Util.defaultColor("energyLabel"),
        { x = 12, y = 148, w = w - 24, h = 42 }, FONT_BOLD, 34, 24)

    local band = tonumber(cell.band)
    for index = 1, 5 do
        local rect = Util.wattsonSegmentRect(index, w, bodyH)
        local active = band ~= nil and band == index - 1
        local color = Util.defaultColor("gaugeOff")
        if active then
            color = Util.colorRgba(cell.color) or Util.defaultColor("value")
        end
        Util.fillRect(surf, rect, color)
    end
end

function _drawEnergyTile(self, surf, cell, rect, accent)
    Util.fillRect(surf, rect, Util.defaultColor("energyPanel"))
    Util.fillRect(surf, { x = rect.x, y = rect.y, w = rect.w, h = 5 }, accent)

    self:_drawFitted(surf, tostring(cell.label or ""),
        Util.defaultColor("energyLabel"),
        { x = rect.x + 8, y = rect.y + 12, w = rect.w - 16, h = 24 },
        FONT_BOLD, 22, 16)
    self:_drawFitted(surf, tostring(cell.value or "--"),
        valueColorForCell(cell),
        { x = rect.x + 6, y = rect.y + 38, w = rect.w - 12, h = 60 },
        FONT_BOLD, 64, 36)
    self:_drawFitted(surf, tostring(cell.unit or ""),
        Util.defaultColor("energyLabel"),
        { x = rect.x + 8, y = rect.y + 102, w = rect.w - 16, h = 24 },
        FONT_REG, 22, 16)
end

function _drawEnergy(self, surf, cells, w, h)
    local layout = Util.energyLayout(w, h)
    Util.fillRect(surf, layout.top, Util.defaultColor("energyPanelAlt"))

    local t = os.date("*t")
    self:_drawFitted(surf, Util.formatClock(t.hour, t.min),
        Util.defaultColor("clockText"), layout.clock, FONT_BOLD, 32, 24, "left")

    local temperature = cells[4]
    if temperature then
        self:_drawFitted(surf, Util.cellText(temperature, false),
            valueColorForCell(temperature), layout.temperature,
            FONT_BOLD, 26, 20, "right")
    end

    local empty = { value = "--", ok = 0 }
    self:_drawEnergyTile(surf, cells[1] or empty, layout.tile1,
        Util.defaultColor("electric"))
    self:_drawEnergyTile(surf, cells[2] or empty, layout.tile2,
        Util.defaultColor("gas"))

    local balance = layout.balance
    Util.fillRect(surf, balance, Util.defaultColor("energyBorder"))
    Util.fillRect(surf, {
        x = balance.x + 2,
        y = balance.y + 2,
        w = balance.w - 4,
        h = balance.h - 4,
    }, Util.defaultColor("energyPanelAlt"))
    local balanceCell = cells[3]
    if balanceCell then
        self:_drawFitted(surf, Util.cellText(balanceCell, true),
            valueColorForCell(balanceCell),
            { x = balance.x + 8, y = balance.y + 4,
              w = balance.w - 16, h = balance.h - 8 },
            FONT_BOLD, 28, 20)
    end
end

function _drawOnScreen(self, surf)
    if not surf then
        return
    end

    local w, h = self.screenW, self.screenH
    if surf.getSize then
        local okSz, w0, h0 = pcall(function() return surf:getSize() end)
        if okSz and w0 and h0 and w0 > 0 and h0 > 0 then
            w, h = w0, h0
            self.screenW, self.screenH = w, h
        end
    end

    local screens = self.screens or {}
    local count = #screens
    local screen = nil
    if count > 0 then
        if self.screenIndex > count then
            self.screenIndex = 1
        end
        screen = screens[self.screenIndex]
        if type(screen) ~= "table" then
            screen = {}
        end
    end

    local cells = (screen and type(screen.cells) == "table") and screen.cells or {}
    local isClock = screen and screen.type == "clock"
    local isWattson = screen and screen.type == "wattson"
    local isEnergy = screen and screen.type == "energy"
    local background = nil
    if isClock then
        background = self.clockBackground
    elseif isWattson and cells[1] then
        background = cells[1].color
    end
    Util.fillRect(surf, { x = 0, y = 0, w = w, h = h },
        Util.backgroundRgba(background))

    if count == 0 then
        local msg = (self.mode == "unconfigured")
            and "HAQuadrant: set screens in LMS settings"
            or "HAQuadrant: waiting for data"
        self:_drawFitted(surf, msg, Util.defaultColor("energyLabel"),
            { x = 0, y = 0, w = w, h = h }, FONT_REG, 24, 16)
        return
    end

    local bodyH = h - FOOTER_H
    if isClock then
        self:_drawClock(surf, w, bodyH)
    elseif isWattson then
        self:_drawWattson(surf, cells[1], w, bodyH)
    elseif isEnergy then
        self:_drawEnergy(surf, cells, w, h)
    else
        local halfW = math.floor(w / 2)
        local halfH = math.floor(bodyH / 2)
        local divider = Util.defaultColor("divider")
        Util.fillRect(surf, { x = halfW, y = 0, w = 1, h = bodyH }, divider)
        Util.fillRect(surf, { x = 0, y = halfH, w = w, h = 1 }, divider)

        for i = 1, 4 do
            local cell = cells[i]
            if cell then
                self:_drawCell(surf, cell, Util.quadrantRect(i, w, bodyH))
            end
        end
    end

    local footer
    if isClock or isWattson or isEnergy then
        footer = string.format("%d/%d", self.screenIndex, count)
    else
        local now = Framework:getTicks()
        local elapsed = now - (self.lastSwitchMs or now)
        local remaining = Util.remainingSeconds(self.rotation, elapsed)
        footer = self:string("HA_QUADRANT_NEXT_IN", self.screenIndex, count, remaining)
    end
    self:_drawFitted(surf, footer, Util.defaultColor("energyLabel"),
        { x = 0, y = bodyH, w = w, h = FOOTER_H }, FONT_REG, 18, 12)
end
