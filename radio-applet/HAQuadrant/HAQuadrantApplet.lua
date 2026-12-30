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
local DESIGN    = Util.design()
local FOOTER_H  = DESIGN.footerH

local function isOk(v)
    -- JSON numbers decode to Lua numbers, and 0 is truthy in Lua
    return v == true or v == 1 or v == "1"
end

-- The framework dispatches window listeners and screensaver open/close
-- calls without pcall; an escaping error kills the jive event task and
-- restarts the whole player. Contain every entry point and log instead.
local function guardedListener(tag, result, fn)
    return function(event)
        local ok, err = pcall(fn, event)
        if not ok and log then
            log:warn("HAQuadrant ", tag, " listener error: ", err)
        end
        return result
    end
end

function openScreensaver(self)
    local ok, err = pcall(function()
        self:_openScreensaver()
    end)
    if not ok and log then
        log:warn("HAQuadrant open error: ", err)
    end
end

function _openScreensaver(self)
    if self.window then
        return
    end

    self.screens      = {}
    self.screenIndex  = 1
    self.rotation     = 10
    self.mode         = ""
    self.clockBackground = nil
    self.priceLevel   = nil
    self.lastSwitchMs = Framework:getTicks()
    self.reqSeq       = 0
    self.sessionSeq   = (self.sessionSeq or 0) + 1
    self.cleanedUp    = false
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
        window:addListener(EVENT_WINDOW_POP, guardedListener("pop", EVENT_UNUSED, function()
            -- A late pop from a previous window must not clean up a new session
            if self.window == window then
                self:_cleanup()
            end
        end))
    end
    if EVENT_WINDOW_INACTIVE then
        window:addListener(EVENT_WINDOW_INACTIVE, guardedListener("inactive", EVENT_UNUSED, function()
            if self.window == window then
                self:_stopTimers()
            end
        end))
    end
    if EVENT_WINDOW_ACTIVE then
        window:addListener(EVENT_WINDOW_ACTIVE, guardedListener("active", EVENT_UNUSED, function()
            if self.window == window then
                self:_startTimers()
                self:_fetchFromServer()
            end
        end))
    end
    if EVENT_WINDOW_RESIZE then
        window:addListener(EVENT_WINDOW_RESIZE, guardedListener("resize", EVENT_UNUSED, function()
            self:_requestRedraw()
        end))
    end
    if EVENT_MOUSE_PRESS then
        window:addListener(EVENT_MOUSE_PRESS, guardedListener("mouse", EVENT_CONSUME, function()
            self:closeScreensaver()
        end))
    elseif EVENT_MOUSE_DOWN then
        window:addListener(EVENT_MOUSE_DOWN, guardedListener("mouse", EVENT_CONSUME, function()
            self:closeScreensaver()
        end))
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
    local ok, err = pcall(function()
        self:_closeScreensaver()
    end)
    if not ok and log then
        log:warn("HAQuadrant close error: ", err)
    end
end

function _closeScreensaver(self)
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
    -- Match the framework API used by working SqueezePlay screensavers (e.g.
    -- Nornode/lms-ha-screensaver): the current player comes from the
    -- getCurrentPlayer service and the server from the player's documented
    -- getSlimServer() method, both called defensively. AppletManager has no
    -- getCurrentPlayer method of its own. Both are nil/false with no LMS.
    local okPlayer, player = pcall(function()
        return appletManager:callService("getCurrentPlayer")
    end)
    if not okPlayer or not player then
        return nil, nil, nil
    end
    local okServer, server = pcall(function() return player:getSlimServer() end)
    local okId, playerId = pcall(function() return player:getId() end)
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
    local session = self.sessionSeq

    pcall(function()
        server:request(
            function(chunk, err)
                -- Comet delivers the raw response event as the only argument
                -- and does not pcall the callback, so a malformed or error
                -- response must be contained here: an escaping error kills
                -- the network socket task mid-dispatch.
                local ok, cbErr = pcall(function()
                    self:_handleScreensResponse(chunk, err, token, session)
                end)
                if not ok and log then
                    log:warn("HAQuadrant response error: ", cbErr)
                end
            end,
            playerId or "",
            { "haquadrant", "screens" }
        )
    end)
end

function _handleScreensResponse(self, chunk, err, token, session)
    if not self.window or token ~= self.reqSeq or session ~= self.sessionSeq then
        return
    end
    -- Error events carry their message in chunk.error (the second callback
    -- argument is never used by Comet); any non-table payload is untrusted.
    if err or type(chunk) ~= "table" or chunk.error
        or type(chunk.data) ~= "table" then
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
    self.priceLevel = Util.priceLevel(data.price_level)
    if self.screenIndex > #self.screens then
        self.screenIndex = 1
    end
    self.lastSwitchMs = Framework:getTicks()
    self:_requestRedraw()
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
    -- closeScreensaver cleans up directly and the pop listener cleans up
    -- again when the hide dispatches; make the second pass a no-op.
    -- sessionSeq is deliberately left untouched: it stays monotonic across
    -- sessions so a stale response can never match a new window's token.
    if self.cleanedUp then
        return
    end
    self.cleanedUp = true
    self:_stopTimers()
    if jnt then
        jnt:unsubscribe(self)
    end
    self.window      = nil
    self.canvas      = nil
    self.screens     = nil
    self.fonts       = nil
    self.clockBackground = nil
    self.priceLevel   = nil
    self.reqSeq      = nil
end

function _requestRedraw(self)
    if not self.canvas then
        return
    end
    local ok, err = pcall(function()
        self.canvas:reDraw()
    end)
    if not ok and log then
        log:warn("HAQuadrant redraw error: ", err)
    end
    -- The canvas has no skin size on some players (e.g. Touch), so mark
    -- the whole screen dirty instead.
    if Framework.reDraw then
        pcall(function() Framework:reDraw(nil) end)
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
-- The first measurement at startSize also yields an estimated fitting size
-- (Util.fitEstimate), so long values jump straight near their fit instead of
-- rendering every ladder candidate. On the Touch each candidate allocates a
-- full text surface; an unfittable value (e.g. an ISO timestamp) used to
-- allocate megabytes per redraw until the player ran out of memory and
-- restarted. The walk from the estimate still uses the legacy ladder, so the
-- chosen size stays on the established candidate list.
function _drawFitted(self, surf, text, color, rect, fontPath, startSize, minSize, align)
    if not text then
        return
    end
    text = tostring(text)
    if text == "" then
        return
    end
    if not rect or rect.w <= 0 or rect.h <= 0 then
        return
    end
    if startSize < minSize then
        return
    end

    local function tryFit(size)
        local font = self:_getFont(fontPath, size)
        if not font then
            return nil
        end
        local textSurf = Surface:drawText(font, color, text)
        if not textSurf then
            return nil
        end
        local tw, th = textSurf:getSize()
        if tw <= rect.w and th <= rect.h then
            return textSurf, tw, th
        end
        return nil, tw, th
    end

    local function blitFit(textSurf, tw, th)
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
    end

    local textSurf, tw, th = tryFit(startSize)
    if textSurf then
        blitFit(textSurf, tw, th)
        return
    end

    local size = Util.fitEstimate(startSize, minSize, tw, th, rect.w, rect.h)
    if not size then
        return
    end
    local alignParity = (size % 2 ~= minSize % 2)
    local tries = 0
    while size >= minSize and tries < 24 do
        tries = tries + 1
        local fitSurf, fitW, fitH = tryFit(size)
        if fitSurf then
            blitFit(fitSurf, fitW, fitH)
            return
        end
        -- Try an odd Fibonacci start once, then rejoin the legacy even-size
        -- ladder. The pure helper keeps every legacy candidate available.
        local nextSize, nextParity = Util.nextFitSize(size, minSize, alignParity)
        if not nextSize then
            break
        end
        size, alignParity = nextSize, nextParity
    end
end

local function fillSemanticGradient(surf, rect, color, direction, steps)
    local light = Util.mixColor(color, 0xFFFFFFFF, 0.18)
    local dark = Util.mixColor(color, 0x000000FF, 0.42)
    if direction == "h" then
        return Util.fillGradient(surf, rect, dark, light,
            steps or DESIGN.space.lg, "h")
    end
    return Util.fillGradient(surf, rect, light, dark,
        steps or DESIGN.space.md, "v")
end

local function drawCard(surf, rect, accent, fill, background)
    Util.fillRect(surf, rect, Util.defaultColor("border"))
    local inner = Util.insetRect(rect, 1)
    local backgroundColor = type(background) == "number"
        and background or Util.backgroundRgba(background)
    if backgroundColor ~= Util.defaultColor("bg") then
        Util.fillGradient(surf, inner,
            Util.defaultColor("bg"), backgroundColor, DESIGN.space.xl, "v")
    else
        Util.fillRect(surf, inner, fill or Util.defaultColor("panel"))
    end
    if accent then
        fillSemanticGradient(surf, {
            x = rect.x + 1,
            y = rect.y + 1,
            w = math.min(DESIGN.accentWidth, math.max(0, rect.w - 2)),
            h = math.max(0, rect.h - 2),
        }, accent, "v", DESIGN.space.md)
    end
end

local function localeText(self, token, ...)
    local ok, value = pcall(self.string, self, token, ...)
    if not ok then
        return nil
    end
    return Util.normalizeText(value)
end

local function adviceText(self, cell)
    local advice = cell.advice
    if advice ~= "cheap" and advice ~= "expensive" then
        return nil, nil
    end

    local value
    if advice == "cheap" then
        value = localeText(self, "HA_QUADRANT_PRICE_CHEAP")
    else
        value = localeText(self, "HA_QUADRANT_PRICE_EXPENSIVE")
    end
    if value == nil then
        return nil, nil
    end

    local minutes = tonumber(cell.minutes)
    local unit
    if minutes and minutes >= 0 and minutes < 1000000 then
        minutes = math.floor(minutes + 0.5)
        if advice == "cheap" then
            unit = localeText(self, "HA_QUADRANT_PRICE_REMAINING", minutes)
        else
            unit = localeText(self, "HA_QUADRANT_PRICE_UNTIL", minutes)
        end
    else
        unit = localeText(self, "HA_QUADRANT_PRICE_UNKNOWN")
    end
    if unit == nil then
        unit = tostring(cell.unit or "")
    end

    local boundary
    if advice == "cheap" then
        boundary = cell.window_end
    else
        boundary = cell.window_start
    end
    local time = Util.formatWindowTime(boundary)
    if time ~= "" then
        local suffix
        if advice == "cheap" then
            suffix = localeText(self, "HA_QUADRANT_PRICE_UNTIL_TIME", time)
        else
            suffix = localeText(self, "HA_QUADRANT_PRICE_FROM", time)
        end
        if suffix ~= nil then
            unit = unit .. " · " .. suffix
        end
    end
    return value, unit
end

local function priceBackgroundColor(cells)
    for index = 1, 4 do
        local cell = cells[index]
        if type(cell) == "table" and isOk(cell.ok)
            and (cell.advice == "cheap" or cell.advice == "expensive")
            and Util.colorRgba(cell.color) then
            return cell.color
        end
    end
    return nil
end

function _drawCell(self, surf, cell, rect, priceBackground)
    if type(cell) ~= "table" then
        cell = {}
    end
    local ok = isOk(cell.ok)
    local valueColor = Util.defaultColor("stale")
    local accent = Util.defaultColor("stale")
    if ok then
        valueColor = Util.colorRgba(cell.color) or Util.defaultColor("value")
        accent = Util.colorRgba(cell.color) or Util.defaultColor("accent")
    end
    local background = priceBackground
    if isOk(cell.color_override) and Util.colorRgba(cell.color) then
        -- An explicit config color wins over the shared price background.
        background = cell.color
    elseif not background and ok then
        background = cell.color
    end
    drawCard(surf, Util.cardRect(rect), accent, nil, background)

    local label = tostring(cell.label or "")
    local value = tostring(cell.value or "--")
    local unit  = tostring(cell.unit or "")
    if ok then
        local adviceValue, adviceUnit = adviceText(self, cell)
        if adviceValue then
            value, unit = adviceValue, adviceUnit
        end
    end

    -- Keep the legacy text rectangle and ratios as the accessibility
    -- baseline; the card is an additive visual layer around it.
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
        FONT_REG, DESIGN.font.quadrantLabel, DESIGN.minFont.quadrantLabel)

    self:_drawFitted(surf, value, valueColor,
        { x = inner.x, y = inner.y + labelH, w = inner.w, h = valueH },
        FONT_BOLD, DESIGN.font.quadrantValue, DESIGN.minFont.quadrantValue)

    if unit ~= "" then
        local unitColor = Util.defaultColor("label")
        local unitFont = FONT_REG
        if ok and isOk(cell.cost_warning) then
            unitColor = Util.colorRgba("red") or valueColor
            unitFont = FONT_BOLD
        end
        self:_drawFitted(surf, unit, unitColor,
            { x = inner.x, y = inner.y + labelH + valueH, w = inner.w, h = unitH },
            unitFont, DESIGN.font.quadrantUnit, DESIGN.minFont.quadrantUnit)
    end
end

function _drawClock(self, surf, w, h, background, priceAccent)
    local t = os.date("*t")
    -- os.date gives a 24-hour hour value; use minutes only, never seconds.
    local text = Util.formatClock(t.hour, t.min)
    local layout = Util.clockLayout(w, h)
    local accent = priceAccent or Util.colorRgba(background)
    if accent then
        fillSemanticGradient(surf, layout.topAccent, accent, "h", DESIGN.space.lg)
    else
        Util.fillGradient(surf, layout.topAccent,
            Util.defaultColor("accent"), Util.defaultColor("cyan"),
            DESIGN.space.lg, "h")
    end
    Util.fillRect(surf, layout.bottomAccent, Util.defaultColor("divider"))
    -- layout.text is the Fibonacci-capped top band when clock fields are
    -- present (clock renders a step smaller) and the legacy full-body rect
    -- otherwise, so field-less clocks keep their original rendering.
    self:_drawFitted(surf, text, Util.defaultColor("clockText"), layout.text,
        FONT_BOLD, DESIGN.font.clock, DESIGN.minFont.clock)
end

local function valueColorForCell(cell)
    if type(cell) == "table" and isOk(cell.ok) then
        return Util.defaultColor("value")
    end
    return Util.defaultColor("stale")
end

-- Additive clock fields: with fields present the digits render in the
-- Fibonacci-capped top band from clockLayout and the fields own the lower
-- margin with a display-height value row, so values render around 45 pt
-- instead of the previous ~17 pt while the clock steps down from 144 pt.
local function _drawClockFields(self, surf, cells, w, h)
    if type(cells) ~= "table" then
        return
    end
    for index = 1, 2 do
        local cell = cells[index]
        local rect = Util.clockFieldRect(index, w, h)
        if type(cell) == "table" and rect then
            Util.fillRect(surf, rect.rule, Util.defaultColor("divider"))
            self:_drawFitted(surf, tostring(cell.label or ""),
                Util.defaultColor("label"), rect.label,
                FONT_REG, DESIGN.font.clockFieldLabel, DESIGN.minFont.clockFieldLabel)
            local valueColor = valueColorForCell(cell)
            if isOk(cell.ok) then
                -- Quadrant logic on the clock: any cell color tints the field
                -- value, whether the plugin derived it from low/high
                -- thresholds or from an explicit config color override,
                -- exactly like quadrant cards.
                local tint = Util.colorRgba(cell.color)
                if tint then
                    valueColor = tint
                end
            end
            self:_drawFitted(surf, Util.cellText(cell, false),
                valueColor, rect.value,
                FONT_BOLD, DESIGN.font.clockFieldValue, DESIGN.minFont.clockFieldValue)
        end
    end
end

function _drawWattson(self, surf, cell, w, bodyH)
    if type(cell) ~= "table" then
        local textRect = { x = 12, y = 80, w = w - 24, h = 60 }
        -- An additive card surrounds, rather than shrinks, the legacy
        -- fallback text rectangle and its original fitting behavior.
        drawCard(surf, {
            x = DESIGN.space.md,
            y = DESIGN.space.display,
            w = math.max(0, w - 2 * DESIGN.space.md),
            h = DESIGN.space.hero,
        }, Util.defaultColor("stale"), Util.defaultColor("panel"))
        self:_drawFitted(surf, self:string("HA_QUADRANT_WATTSUN_CONFIG"),
            Util.defaultColor("energyLabel"), textRect,
            FONT_BOLD, DESIGN.font.fallback, DESIGN.minFont.fallback)
        return
    end

    local accent = Util.colorRgba(cell.color) or Util.defaultColor("accent")
    fillSemanticGradient(surf, {
        x = DESIGN.space.lg,
        y = DESIGN.space.xs,
        w = DESIGN.space.display,
        h = DESIGN.space.xs,
    }, accent, "h", DESIGN.space.lg)
    -- Keep all three legacy Wattson text rectangles unchanged.
    self:_drawFitted(surf, tostring(cell.label or ""),
        Util.defaultColor("energyLabel"),
        { x = 12, y = 6, w = w - 24, h = 28 },
        FONT_REG, DESIGN.font.wattsonLabel, DESIGN.minFont.wattsonLabel)
    self:_drawFitted(surf, tostring(cell.value or "--"),
        valueColorForCell(cell),
        { x = 12, y = 36, w = w - 24, h = 110 },
        FONT_BOLD, DESIGN.font.wattsonValue, DESIGN.minFont.wattsonValue)
    self:_drawFitted(surf, tostring(cell.unit or ""),
        Util.defaultColor("energyLabel"),
        { x = 12, y = 148, w = w - 24, h = 42 },
        FONT_BOLD, DESIGN.font.wattsonUnit, DESIGN.minFont.wattsonUnit)

    local band = tonumber(cell.band)
    for index = 1, 5 do
        local rect = Util.wattsonGaugeRect(index, w, bodyH)
        local active = band ~= nil and band == index - 1
        Util.fillRect(surf, rect, Util.defaultColor("border"))
        if active then
            fillSemanticGradient(surf, Util.insetRect(rect, 1), accent,
                "h", DESIGN.space.md)
        else
            Util.fillRect(surf, Util.insetRect(rect, 1),
                Util.defaultColor("gaugeOff"))
        end
    end
end

function _drawEnergyTile(self, surf, cell, rect, accent)
    if type(cell) ~= "table" then
        cell = { value = "--", ok = 0 }
    end
    -- Card geometry is additive; all original text rectangles below remain
    -- byte-for-byte equivalent to the legacy renderer. Smaller targets keep
    -- the original tile painting rather than gaining a new overlap.
    if rect.h < 132 then
        Util.fillRect(surf, rect, Util.defaultColor("energyPanel"))
        fillSemanticGradient(surf,
            { x = rect.x, y = rect.y, w = rect.w, h = 5 },
            accent, "h", DESIGN.space.lg)
    else
        drawCard(surf, Util.cardRect(rect), accent, Util.defaultColor("energyPanel"))
    end

    self:_drawFitted(surf, tostring(cell.label or ""),
        Util.defaultColor("energyLabel"),
        { x = rect.x + 8, y = rect.y + 12, w = rect.w - 16, h = 24 },
        FONT_BOLD, DESIGN.font.energyLabel, DESIGN.minFont.energyLabel)
    self:_drawFitted(surf, tostring(cell.value or "--"),
        valueColorForCell(cell),
        { x = rect.x + 6, y = rect.y + 38, w = rect.w - 12, h = 60 },
        FONT_BOLD, DESIGN.font.energyValue, DESIGN.minFont.energyValue)
    self:_drawFitted(surf, tostring(cell.unit or ""),
        Util.defaultColor("energyLabel"),
        { x = rect.x + 8, y = rect.y + 102, w = rect.w - 16, h = 24 },
        FONT_REG, DESIGN.font.energyUnit, DESIGN.minFont.energyUnit)
end

function _drawEnergy(self, surf, cells, w, h)
    local layout = Util.energyLayout(w, h)
    Util.fillRect(surf, layout.top, Util.defaultColor("energyPanelAlt"))
    if h >= 272 then
        Util.fillRect(surf, {
            x = 0, y = layout.top.h - 1, w = w, h = 1,
        }, Util.defaultColor("divider"))
    end

    local t = os.date("*t")
    self:_drawFitted(surf, Util.formatClock(t.hour, t.min),
        Util.defaultColor("clockText"), layout.clock,
        FONT_BOLD, DESIGN.font.energyClock, DESIGN.minFont.energyClock, "left")

    local temperature = cells[4]
    if temperature then
        self:_drawFitted(surf, Util.cellText(temperature, false),
            valueColorForCell(temperature), layout.temperature,
            FONT_BOLD, DESIGN.font.energyTemperature,
            DESIGN.minFont.energyTemperature, "right")
    end

    local empty = { value = "--", ok = 0 }
    -- Keep the original positional accents and role order. These colors do
    -- not assign entity domains; solar and other helpers remain valid here.
    self:_drawEnergyTile(surf, cells[1] or empty, layout.tile1,
        Util.defaultColor("electric"))
    self:_drawEnergyTile(surf, cells[2] or empty, layout.tile2,
        Util.defaultColor("gas"))

    local balance = layout.balance
    if h < 272 then
        Util.fillRect(surf, balance, Util.defaultColor("energyBorder"))
        Util.fillRect(surf, {
            x = balance.x + 2, y = balance.y + 2,
            w = balance.w - 4, h = balance.h - 4,
        }, Util.defaultColor("energyPanelAlt"))
    else
        drawCard(surf, Util.cardRect(balance), Util.defaultColor("accent"),
            Util.defaultColor("energyPanelAlt"))
    end
    local balanceCell = type(cells[3]) == "table" and cells[3] or empty
    -- Preserve the original combined balance text and fitting rectangle,
    -- including the same placeholder used by missing primary tiles.
    self:_drawFitted(surf, Util.cellText(balanceCell, true),
        valueColorForCell(balanceCell),
        { x = balance.x + 8, y = balance.y + 4,
          w = balance.w - 16, h = balance.h - 8 },
        FONT_BOLD, DESIGN.font.balance, DESIGN.minFont.balance)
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

    local screens = type(self.screens) == "table" and self.screens or {}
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
    elseif isWattson and type(cells[1]) == "table" then
        background = cells[1].color
    end
    local priceAccent, priceBackground
    if isClock or (not isWattson and not isEnergy) then
        priceAccent, priceBackground = Util.priceColors(self.priceLevel)
    end
    local backgroundRect = { x = 0, y = 0, w = w, h = h }
    local backgroundColor = Util.backgroundRgba(background)
    if isClock and priceBackground then
        backgroundColor = priceBackground
    end
    if backgroundColor == Util.defaultColor("bg") then
        Util.fillRect(surf, backgroundRect, backgroundColor)
    else
        Util.fillGradient(surf, backgroundRect,
            Util.defaultColor("bg"), backgroundColor, DESIGN.space.xl, "v")
    end

    if count == 0 then
        local msg
        if self.mode == "unconfigured" then
            msg = localeText(self, "HA_QUADRANT_UNCONFIGURED")
        else
            msg = localeText(self, "HA_QUADRANT_WAITING")
        end
        msg = msg or "HAQuadrant"
        local rect = { x = 0, y = 0, w = w, h = h }
        drawCard(surf, Util.cardRect(rect), nil, Util.defaultColor("panel"))
        -- Keep the long status message clear of the side accent. The shared
        -- Fibonacci top rule adds hierarchy without changing its text rect.
        Util.fillGradient(surf, Util.clockLayout(w, h).topAccent,
            Util.defaultColor("accent"), Util.defaultColor("cyan"),
            DESIGN.space.lg, "h")
        -- The original full-screen text rectangle and minimum remain intact.
        self:_drawFitted(surf, msg, Util.defaultColor("energyLabel"), rect,
            FONT_REG, DESIGN.font.empty, DESIGN.minFont.empty)
        return
    end

    local bodyH = h - FOOTER_H
    if isClock then
        self:_drawClock(surf, w, bodyH, background, priceAccent)
        _drawClockFields(self, surf, cells, w, bodyH)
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

        local sharedPriceBackground = priceBackground or priceBackgroundColor(cells)
        for i = 1, 4 do
            local cell = cells[i]
            if cell then
                self:_drawCell(surf, cell, Util.quadrantRect(i, w, bodyH), sharedPriceBackground)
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
    Util.fillRect(surf, {
        x = DESIGN.space.lg,
        y = math.max(0, bodyH - DESIGN.space.hairline),
        w = math.max(0, w - 2 * DESIGN.space.lg),
        h = DESIGN.space.hairline,
    }, Util.defaultColor("divider"))
    self:_drawFitted(surf, footer, Util.defaultColor("energyLabel"),
        { x = 0, y = bodyH, w = w, h = FOOTER_H },
        FONT_REG, DESIGN.font.footer, DESIGN.minFont.footer)
end
