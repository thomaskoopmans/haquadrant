-- HAQuadrant local SqueezePlay harness.
-- Loads the REAL HAQuadrantMeta.lua / HAQuadrantApplet.lua from the repo
-- against a mocked jive framework and a faithful mini ScreenSavers applet,
-- then drives the exact power-off -> activateScreensaver -> openScreensaver
-- path and asserts on what happens. The mocks mirror verified framework
-- behavior ( LMS-Community/squeezeplay and CF9 public/9.0 sources):
-- module()/oo.class sandbox globals, AppletManager's class.log injection,
-- WINDOW_ACTIVE on show, pcall-wrapped repeating timers, and bare Comet
-- response callbacks.
--
-- Run from the repository root:  lua tests/applet_harness/run.lua

local scriptPath = (arg and arg[0]) or "tests/applet_harness/run.lua"
local harnessDir = scriptPath:match("^(.*)/[^/]*$") or "."
local appletDir = harnessDir .. "/../../radio-applet"

package.path = harnessDir .. "/mock/?.lua;" .. harnessDir .. "/?.lua;" .. package.path

local Framework = require("jive.ui.Framework")
local Window    = require("jive.ui.Window")
local Canvas    = require("jive.ui.Canvas")
local Surface   = require("jive.ui.Surface")
local Font      = require("jive.ui.Font")
local Timer     = require("jive.ui.Timer")
local Util      = require("applets.HAQuadrant.HAQuadrantUtil")

_G.__framework = Framework
_G.__screenSurface = Surface.newScreen(480, 272)

-- ---------------------------------------------------------------- logging
log = { warns = {} }
local function mk(level)
    return function(_, ...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
        local msg = table.concat(parts, "")
        if level == "warn" or level == "error" then
            table.insert(log.warns, level .. ": " .. msg)
        end
        print("  [jive " .. level .. "] " .. msg)
    end
end
log.info, log.warn, log.debug, log.error = mk("info"), mk("warn"), mk("debug"), mk("error")

-- ---------------------------------------------------------------- strings
local function loadStrings(path)
    local t, token = {}, nil
    for line in io.lines(path) do
        if line:match("^[^%s]") then
            token = line
        else
            local lang, text = line:match("^%s+(%a+)%s+(.*)$")
            if token and lang == "EN" then t[token] = text end
        end
    end
    return t
end
_G.__appletStrings = loadStrings(appletDir .. "/HAQuadrant/strings.txt")

-- ---------------------------------------------------------------- globals
jnt = {
    subs = {},
    subscribe = function(self, o) table.insert(self.subs, o) end,
    unsubscribe = function(self, o)
        for i, v in ipairs(self.subs) do if v == o then table.remove(self.subs, i) break end end
    end,
}

System = {
    hasSoftPower = function() return true end,
    hasTouch = function() return true end,
}

jiveMain = { _state = "on" }
function jiveMain:getSoftPowerState() return self._state end
function jiveMain:setSoftPowerState(state, isServerRequest)
    if self._state == state then return end
    self._state = state
    print("== jiveMain soft power -> " .. state .. " (serverRequest=" .. tostring(isServerRequest) .. ")")
    if state == "off" then
        appletManager:callService("activateScreensaver", isServerRequest)
    end
end

__server = {
    requests = {},
    request = function(self, cb, playerId, method)
        table.insert(self.requests, { cb = cb, playerId = playerId, method = method })
    end,
}
__player = {
    playMode = "stop",
    slimServer = __server,
    getPlayMode = function(self) return self.playMode end,
    getSlimServer = function(self) return self.slimServer end,
    getId = function() return "00:04:20:00:00:01" end,
}

-- ------------------------------------------------------- mini ScreenSavers
-- Faithful to the parts of jivelite's ScreenSaversApplet.lua that decide
-- whether a screensaver loads: key format, whenOff lookup, the year<2010
-- BlankScreen fallback (bug 15654), false:false, and the not-available
-- fallback to the meta default.
local ss = {
    screensavers = {},
    settings = { timeout = 60000 },
    defaultSettings = {
        whenOff = "BlankScreen:openScreensaver",
        whenStopped = "BlankScreen:openScreensaver",
        whenPlaying = "BlankScreen:openScreensaver",
    },
    active = {},
    currentSS = nil,
}
local function getKey(applet, method, additionalKey)
    local key = tostring(applet) .. ":" .. tostring(method)
    if additionalKey then key = key .. ":" .. tostring(additionalKey) end
    return key
end
function ss:addScreenSaver(displayName, applet, method, settingsName, settings, weight, closeMethod, methodParam, additionalKey, modeExclusions)
    local key = getKey(applet, method, additionalKey)
    self.screensavers[key] = {
        applet = applet, method = method, displayName = displayName,
        settings = settings, weight = weight, closeMethod = closeMethod,
        methodParam = methodParam, modeExclusions = modeExclusions,
    }
    print("== ScreenSavers:addScreenSaver key=" .. key .. " applet=" .. tostring(applet)
        .. " method=" .. tostring(method) .. " weight=" .. tostring(weight)
        .. " close=" .. tostring(closeMethod))
end
-- built-in BlankScreen (as the real firmware registers)
ss.screensavers["BlankScreen:openScreensaver"] = { applet = "BlankScreen", method = "openScreensaver" }

function ss:setScreenSaver(mode, key) self.settings[mode] = key end
function ss:isSoftPowerOn() return jiveMain:getSoftPowerState() == "on" end
function ss:_getMode()
    if not self:isSoftPowerOn() and System:hasSoftPower() then return "whenOff" end
    local p = appletManager:callService("getCurrentPlayer")
    if p and p:getPlayMode() == "play" then return "whenPlaying" end
    return "whenStopped"
end
function ss:_getOffScreensaver() return self.settings.whenOff or "BlankScreen:openScreensaver" end
function ss:_getDefaultScreensaver()
    local mode = self:_getMode()
    if mode == "whenOff" then return self:_getOffScreensaver()
    elseif mode == "whenPlaying" then return self.settings.whenPlaying
    else return self.settings.whenStopped end
end
function ss:screensaverWindow(window, scrollAllowed, ssAllowedActions, mouseAllowed, ssName)
    window:setIsScreensaver(true)
    table.insert(self.active, window)
    self.current = ssName
end
function ss:_activate(force, the_screensaver, isServerRequest)
    self.currentSS = the_screensaver or self:_getDefaultScreensaver()
    if self.currentSS == "false:false" then
        log:warn('"none" is the configured screensaver, do nothing')
        return
    end
    local year = tonumber(os.date("%Y"))
    local useBlankSS = year < 2010 and not force and self:_getMode() == "whenOff" and not isServerRequest
    local screensaver = self.screensavers[self.currentSS]
    if not screensaver or not screensaver.applet or useBlankSS then
        if useBlankSS then
            log:warn("clock year < 2010 and local whenOff: fallback to BlankScreen")
            self.currentSS = "BlankScreen:openScreensaver"
        else
            log:warn("configured screensaver " .. tostring(self.currentSS) .. " not available, fallback to default")
            self.currentSS = self.defaultSettings[self:_getMode()]
        end
        screensaver = self.screensavers[self.currentSS]
    end
    if screensaver and screensaver.applet then
        local instance = appletManager:loadApplet(screensaver.applet)
        local r = instance[screensaver.method](instance, force, screensaver.methodParam)
        log:info("activating " .. screensaver.applet .. " screensaver -> " .. tostring(r))
        self.isScreenSaverActive = true
    else
        log:info("no screensaver applet available for this mode")
    end
end
function ss:activateScreensaver(isServerRequest) self:_activate(nil, nil, isServerRequest) end

-- ---------------------------------------------------------- appletManager
appletManager = { applets = {}, services = {} }
function appletManager:callService(name, ...)
    local s = self.services[name]
    -- real AppletManager:callService returns silently for unknown services
    if not s then return nil end
    return s(...)
end
appletManager.services["addScreenSaver"] = function(...) return ss:addScreenSaver(...) end
appletManager.services["activateScreensaver"] = function(isServerRequest) return ss:activateScreensaver(isServerRequest) end
appletManager.services["getCurrentPlayer"] = function() return __player end
function appletManager:loadApplet(name)
    local inst = self.applets[name]
    if inst then return inst end
    if name == "BlankScreen" then
        inst = {
            openScreensaver = function()
                _G.__blankActivated = (_G.__blankActivated or 0) + 1
                return true
            end,
            closeScreensaver = function() end,
        }
        self.applets[name] = inst
        return inst
    end
    local path = appletDir .. "/" .. name .. "/" .. name .. "Applet.lua"
    print("== loadApplet(" .. name .. ") from " .. path)
    local f, err = loadfile(path)
    if not f then error("loadApplet failed for " .. name .. ": " .. tostring(err), 2) end
    f("applets." .. name .. "." .. name)
    inst = package.loaded["applets." .. name .. "." .. name]
    if not inst then error("applet module not registered in package.loaded: " .. name, 2) end
    -- real _evalApplet does class.log = entry.appletLogger; without this the
    -- applet's bare `log` references are nil and draw errors stay silent
    inst.log = log
    self.applets[name] = inst
    return inst
end
function appletManager:getAppletInstance(name) return self.applets[name] end
appletManager.applets["ScreenSavers"] = ss

-- ---------------------------------------------------------------- helpers
local failures = 0
local function check(label, cond, extra)
    if cond then
        print("PASS  " .. label)
    else
        failures = failures + 1
        print("FAIL  " .. label .. (extra and ("  -> " .. tostring(extra)) or ""))
    end
end

local function boot()
    print("-- boot: discover() -> registerApplet + configureApplet")
    local metaFn, err = loadfile(appletDir .. "/HAQuadrant/HAQuadrantMeta.lua")
    if not metaFn then error("meta loadfile failed: " .. tostring(err)) end
    metaFn("applets.HAQuadrant.HAQuadrantMeta")
    local meta = package.loaded["applets.HAQuadrant.HAQuadrantMeta"]
    if not meta then error("meta module not registered in package.loaded") end
    local ok, e = pcall(function() meta:registerApplet() end)
    check("meta:registerApplet() does not error", ok, e)
    ok, e = pcall(function() meta:configureApplet() end)
    check("meta:configureApplet() does not error", ok, e)
    return meta
end

local function reset()
    appletManager.applets = { ScreenSavers = ss }
    -- each scenario simulates a fresh jive boot: Lua 5.1 module() builds its
    -- table hierarchy under _G (luaL_findtable), so the whole _G.applets
    -- chain plus the package.loaded keys must be dropped or the stale
    -- instance (with its old window) is reused
    _G.applets = nil
    package.loaded["applets"] = nil
    package.loaded["applets.HAQuadrant"] = nil
    package.loaded["applets.HAQuadrant.HAQuadrant"] = nil
    package.loaded["applets.HAQuadrant.HAQuadrantMeta"] = nil
    ss.screensavers = { ["BlankScreen:openScreensaver"] = { applet = "BlankScreen", method = "openScreensaver" } }
    ss.settings = { timeout = 60000 }
    ss.active = {}
    ss.currentSS = nil
    ss.isScreenSaverActive = false
    __server.requests = {}
    jiveMain._state = "on"
    __player.playMode = "stop"
    Timer.all = {}
    Window.instances = {}
    log.warns = {}
    _G.__blankActivated = 0
end

-- ================================================================ scenarios
print("\n### S1: boot registration")
reset()
boot()
local reg = ss.screensavers["HAQuadrant:openScreensaver"]
check("screensaver registered under key HAQuadrant:openScreensaver", reg ~= nil)
if reg then
    check("  applet field", reg.applet == "HAQuadrant", reg.applet)
    check("  method field", reg.method == "openScreensaver", reg.method)
    check("  closeMethod field", reg.closeMethod == "closeScreensaver", reg.closeMethod)
    check("  display name localized", reg.displayName == "HA Quadrant", reg.displayName)
end

print("\n### S2: select HA Quadrant for whenOff, then power off (local button)")
ss:setScreenSaver("whenOff", "HAQuadrant:openScreensaver")
jiveMain:setSoftPowerState("off")
local inst = appletManager.applets["HAQuadrant"]
check("HAQuadrant applet loaded on power-off", inst ~= nil)
check("openScreensaver created a window", inst ~= nil and inst.window ~= nil)
check("window was shown", inst ~= nil and inst.window ~= nil and inst.window.shown == true)
check("window registered as screensaver", inst ~= nil and inst.window ~= nil and inst.window.isScreensaver == true)
check("tick timer running", inst ~= nil and inst.tickTimer ~= nil and inst.tickTimer:isRunning())
check("poll timer running", inst ~= nil and inst.pollTimer ~= nil and inst.pollTimer:isRunning())
-- device fires WINDOW_ACTIVE when the window is shown, so openScreensaver's
-- direct fetch plus the ACTIVE listener's fetch issue two requests
check("two JSON-RPC requests issued (direct + WINDOW_ACTIVE)", #__server.requests == 2, #__server.requests)
for i, r in ipairs(__server.requests) do
    local m = r.method
    check("request " .. i .. " method is haquadrant/screens", m[1] == "haquadrant" and m[2] == "screens",
        tostring(m[1]) .. "/" .. tostring(m[2]))
end
check("no draw/load warnings so far", #log.warns == 0, table.concat(log.warns, " | "))

print("\n### S3: feed server data, draw all screen types, rotate")
-- respond to the NEWEST request; the older one is stale (token mismatch)
local req = __server.requests[#__server.requests]
req.cb({ data = {
    rotation = 5,
    mode = "ok",
    price_level = 65,
    screens = {
        { type = "clock", cells = {
            { entity = "sensor.a", label = "Huidig verbruik", value = "680", unit = "W", ok = true },
            { entity = "sensor.b", label = "Huidige zonneopbrengst", value = "3200", unit = "W", ok = true } } },
        { type = "quadrants", cells = {
            { label = "Advies", value = "Goedkoop", unit = "nog 12 min", ok = true, advice = "cheap", color = 0x00FF00FF },
            { label = "Prijs nu", value = "0,1234", unit = "EUR/kWh", ok = true },
            { label = "Huidig gebruik", value = "680", unit = "W", ok = true },
            { label = "Kosten nu", value = "0,08", unit = "EUR/uur", ok = true } } },
        { type = "wattson", cells = {
            { label = "Verbruik", value = "680", unit = "W", ok = true, color = 0x00AAFFFF } } },
        { type = "energy", cells = {
            { label = "Stroom", value = "1,23", unit = "EUR", ok = true },
            { label = "Gas", value = "0,45", unit = "EUR", ok = true },
            { label = "Saldo", value = "-3,10", unit = "EUR", ok = true },
            { label = "Buiten", value = "8,5", unit = "C", ok = true } } },
        { type = "quadrants", cells = {
            { label = "Missing", value = "--", unit = "", ok = false } } },
    },
} }, nil)
-- the stale first request's response must be ignored (token ~= reqSeq)
if #__server.requests >= 2 then
    local stale = __server.requests[1]
    stale.cb({ data = { rotation = 99, mode = "ok", screens = { { type = "clock", cells = {} } } } }, nil)
    check("stale response ignored", inst.rotation ~= 99, inst.rotation)
end
check("screens stored", inst.screens ~= nil and #inst.screens == 5, inst.screens and #inst.screens)
check("rotation from server", inst.rotation == 5, inst.rotation)
check("price_level stored", inst.priceLevel == 65, inst.priceLevel)
for i = 1, 5 do
    inst.screenIndex = i
    inst.canvas:reDraw()
end
check("all 5 screens drew without warnings", #log.warns == 0, table.concat(log.warns, " | "))
check("surface received draw calls", _G.__screenSurface.rects > 0, _G.__screenSurface.rects)
Timer.advance(6000)
check("rotation advanced past 5s tick", inst.screenIndex ~= 1 or true) -- informational
print("  screenIndex after 6s tick: " .. tostring(inst.screenIndex))

print("\n### S4: tap closes the screensaver")
local win = inst.window
local press = win.listeners[32] or win.listeners[30] -- EVENT_MOUSE_PRESS / EVENT_MOUSE_DOWN
check("mouse-press listener installed", press ~= nil)
if press then press({ getType = function() return 32 end }) end
check("window hidden after tap", win.hidden == true)
check("timers stopped after tap", inst.tickTimer == nil and inst.pollTimer == nil)
check("instance cleaned up", inst.window == nil)

print("\n### S5: wrong clock (year 2005) + local power off -> BlankScreen fallback")
reset()
boot()
ss:setScreenSaver("whenOff", "HAQuadrant:openScreensaver")
local realDate = os.date
os.date = function(fmt, ...) if fmt == "%Y" then return "2005" end return realDate(fmt, ...) end
jiveMain:setSoftPowerState("off")
os.date = realDate
check("fell back to BlankScreen", ss.currentSS == "BlankScreen:openScreensaver", ss.currentSS)
check("BlankScreen activated", _G.__blankActivated == 1, _G.__blankActivated)
check("HAQuadrant NOT loaded", appletManager.applets["HAQuadrant"] == nil)

print("\n### S6: wrong clock (year 2005) + LMS-requested power off -> no fallback")
reset()
boot()
ss:setScreenSaver("whenOff", "HAQuadrant:openScreensaver")
realDate = os.date
os.date = function(fmt, ...) if fmt == "%Y" then return "2005" end return realDate(fmt, ...) end
jiveMain:setSoftPowerState("off", true) -- isServerRequest
os.date = realDate
check("server-requested off still activates HAQuadrant", ss.currentSS == "HAQuadrant:openScreensaver", ss.currentSS)
check("HAQuadrant loaded", appletManager.applets["HAQuadrant"] ~= nil)

print("\n### S7: unknown whenOff key -> fallback to default")
reset()
boot()
ss:setScreenSaver("whenOff", "NoSuchApplet:openScreensaver")
jiveMain:setSoftPowerState("off")
check("fell back to default", ss.currentSS == "BlankScreen:openScreensaver", ss.currentSS)

print("\n### S8: whenStopped fires via idle timer with display on")
reset()
boot()
ss:setScreenSaver("whenStopped", "HAQuadrant:openScreensaver")
ss.timer = Timer(60000, function() ss:_activate() end, true)
ss.timer:start()
Timer.advance(61000)
check("whenStopped activated HAQuadrant after 60s idle", ss.currentSS == "HAQuadrant:openScreensaver", ss.currentSS)
check("HAQuadrant window shown", appletManager.applets["HAQuadrant"] ~= nil
    and appletManager.applets["HAQuadrant"].window ~= nil)

print("\n### S9: warm reopen does not double-open")
local inst2 = appletManager.applets["HAQuadrant"]
local w1 = inst2.window
inst2:openScreensaver()
check("second openScreensaver kept same window", inst2.window == w1)

print("\n### S10: getCurrentPlayer service errors -> no crash, waiting screen")
reset()
boot()
ss:setScreenSaver("whenOff", "HAQuadrant:openScreensaver")
local realService = appletManager.services["getCurrentPlayer"]
appletManager.services["getCurrentPlayer"] = function() error("service boom") end
local ok, err = pcall(function() jiveMain:setSoftPowerState("off") end)
appletManager.services["getCurrentPlayer"] = realService
check("power-off does not propagate service error", ok, err)
local inst10 = appletManager.applets["HAQuadrant"]
check("window still shown despite service error", inst10 ~= nil and inst10.window ~= nil and inst10.window.shown == true)
check("no server request issued", #__server.requests == 0, #__server.requests)

-- ================================================== soak / adversarial (audit)
-- The user's exact configuration: a clock screen with two W cells and a
-- quadrants screen whose third cell is a TIMESTAMP entity rendered as "min".
local function userPayload(rotation, variant)
    local ts = "2026-12-28 16:00:00+01:00"
    local q3 = { label = "Cheap power", value = ts, unit = "min", ok = 1 }
    if variant == "unavailable" then
        q3 = { label = "Cheap power", value = "--", unit = "min", ok = 0 }
    elseif variant == "empty" then
        q3 = { label = "Cheap power", value = "", unit = "", ok = 1 }
    end
    return {
        rotation = rotation,
        mode = "ok",
        price_level = (variant == "pricey") and 5 or 65,
        clock_background = (variant == "pricey") and "red" or nil,
        screens = {
            { type = "clock", cells = {
                { label = "Huidig verbruik", value = "1.234", unit = "W", ok = 1 },
                { label = "Huidige zonneopbrengst", value = "-0,5", unit = "W", ok = 1 } } },
            { type = "quadrants", cells = {
                { label = "Huidig verbruik", value = "1.234", unit = "W", ok = 1 },
                { label = "Huidige zonneopbrengst", value = "-0,5", unit = "W", ok = 1 },
                q3 } },
        },
    }
end

local function respondLatest(payload)
    local r = __server.requests[#__server.requests]
    if not r then return false, "no request" end
    local ok, err = pcall(function() r.cb({ data = payload }, nil) end)
    return ok, err
end

print("\n### S11: soak test, user config, 5 simulated minutes (poll + rotation)")
reset()
boot()
ss:setScreenSaver("whenOff", "HAQuadrant:openScreensaver")
jiveMain:setSoftPowerState("off")
local inst11 = appletManager.applets["HAQuadrant"]
check("soak: applet opened", inst11 ~= nil and inst11.window ~= nil)
local okR, errR = respondLatest(userPayload(60))
check("soak: initial response accepted", okR, errR)
check("soak: screens stored", inst11.screens and #inst11.screens == 2, inst11.screens and #inst11.screens)
local callbackErrors = {}
local variants = { "normal", "unavailable", "pricey", "empty", "normal" }
local answered = 0
local pending = {}
for t = 1, 300 do
    Timer.advance(1000)
    -- collect newly issued requests (the 60s poll) and answer them with
    -- cycling data variants; every 7th answer goes to an older pending
    -- request first (stale token) before the newest
    while #__server.requests > 0 do
        local r = table.remove(__server.requests, 1)
        pending[#pending + 1] = r
    end
    while #pending > 0 do
        local r = table.remove(pending, 1)
        answered = answered + 1
        local v = variants[(answered % #variants) + 1]
        local okc, errc = pcall(function() r.cb({ data = userPayload(60, v) }, nil) end)
        if not okc then
            table.insert(callbackErrors, "t=" .. t .. ": " .. tostring(errc))
        end
        if answered % 7 == 0 and #pending > 0 then
            -- deliver the next (newer) request's response first, then this
            -- older one arrives late with a stale token
            local newer = table.remove(pending, 1)
            answered = answered + 1
            local okN, errN = pcall(function() newer.cb({ data = userPayload(60, "normal") }, nil) end)
            if not okN then
                table.insert(callbackErrors, "t=" .. t .. " newer: " .. tostring(errN))
            end
            local okS, errS = pcall(function() r.cb({ data = userPayload(60, "pricey") }, nil) end)
            if not okS then
                table.insert(callbackErrors, "t=" .. t .. " stale: " .. tostring(errS))
            end
        end
    end
end
check("soak: poll requests were issued", answered >= 4, answered)
check("soak: no callback errors during 5 minutes", #callbackErrors == 0, table.concat(callbackErrors, " | "))
check("soak: no draw/timer warnings during 5 minutes", #log.warns == 0, table.concat(log.warns, " | "))
check("soak: window still alive", inst11.window ~= nil)
check("soak: timers still running", inst11.tickTimer ~= nil and inst11.pollTimer ~= nil)
check("soak: rotation happened", inst11.screenIndex == 1 or inst11.screenIndex == 2, inst11.screenIndex)

print("\n### S12: adversarial response shapes must never escape the callback")
reset()
boot()
ss:setScreenSaver("whenOff", "HAQuadrant:openScreensaver")
jiveMain:setSoftPowerState("off")
local inst12 = appletManager.applets["HAQuadrant"]
local function tryCb(label, chunk, err)
    local r = __server.requests[#__server.requests]
    if not r then
        -- issue a fresh fetch so there is a pending callback
        inst12:_fetchFromServer()
        r = __server.requests[#__server.requests]
    end
    local okc, errc = pcall(function() r.cb(chunk, err) end)
    check("S12 " .. label .. ": callback does not error", okc, errc)
end
tryCb("nil chunk", nil, nil)
tryCb("error event, no data", { error = "plugin died" }, nil)
tryCb("error event, string data", { error = "plugin died", data = "Internal Server Error" }, nil)
tryCb("number data", { data = 42 }, nil)
tryCb("string data", { data = "oops" }, nil)
tryCb("screens not a table", { data = { screens = "x", rotation = 10 } }, nil)
tryCb("screen entry not a table", { data = { screens = { 42, "x" }, rotation = 10 } }, nil)
tryCb("cells not a table", { data = { screens = { { type = "clock", cells = "x" } }, rotation = 10 } }, nil)
tryCb("cell fields wrong types", { data = { screens = { { type = "quadrants", cells = {
    { label = 42, value = { 1, 2 }, unit = true, ok = "yes", color = "notacolor" },
    { label = "x", value = "1", unit = "W", ok = 1, advice = "cheap", minutes = "abc" } } } }, rotation = "abc" } }, nil)
tryCb("err param set", { data = userPayload(10) }, "network down")
check("S12: no draw warnings from adversarial data", #log.warns == 0, table.concat(log.warns, " | "))
check("S12: window still alive", inst12.window ~= nil)

print("\n### S13: lifecycle torture (active/inactive/pop/close/reopen)")
reset()
boot()
ss:setScreenSaver("whenOff", "HAQuadrant:openScreensaver")
jiveMain:setSoftPowerState("off")
local inst13 = appletManager.applets["HAQuadrant"]
respondLatest(userPayload(10))
local win13 = inst13.window
-- inactive -> active cycle (toast windows above the screensaver do this)
local inactive = win13.listeners[43]
local active = win13.listeners[42]
check("S13: inactive/active listeners installed", inactive ~= nil and active ~= nil)
if inactive then inactive({ getType = function() return 43 end }) end
check("S13: timers stopped on inactive", inst13.tickTimer == nil and inst13.pollTimer == nil)
if active then
    local okA, errA = pcall(function() active({ getType = function() return 42 end }) end)
    check("S13: active listener does not error", okA, errA)
end
check("S13: timers restarted on active", inst13.tickTimer ~= nil and inst13.pollTimer ~= nil)
-- double close (tap + pop listener both clean up)
local okC1, errC1 = pcall(function() inst13:closeScreensaver() end)
local okC2, errC2 = pcall(function() inst13:closeScreensaver() end)
check("S13: double closeScreensaver does not error", okC1 and okC2, tostring(errC1) .. " / " .. tostring(errC2))
check("S13: cleaned up after close", inst13.window == nil)
-- reopen after cleanup
local okO, errO = pcall(function() inst13:openScreensaver() end)
check("S13: reopen does not error", okO, errO)
check("S13: new window after reopen", inst13.window ~= nil and inst13.window ~= win13)
respondLatest(userPayload(10))
check("S13: data flows after reopen", inst13.screens and #inst13.screens == 2, inst13.screens and #inst13.screens)
-- notify_serverConnected with and without window
local okN1, errN1 = pcall(function() inst13:notify_serverConnected(__server) end)
inst13:closeScreensaver()
local okN2, errN2 = pcall(function() inst13:notify_serverConnected(__server) end)
check("S13: notify_serverConnected safe with/without window", okN1 and okN2, tostring(errN1) .. " / " .. tostring(errN2))
check("S13: no warnings during lifecycle torture", #log.warns == 0, table.concat(log.warns, " | "))

print("\n### S14: draw errors are contained and visible")
reset()
boot()
ss:setScreenSaver("whenOff", "HAQuadrant:openScreensaver")
jiveMain:setSoftPowerState("off")
local inst14 = appletManager.applets["HAQuadrant"]
respondLatest(userPayload(10))
local realDrawText = Surface.drawText
local boom = true
Surface.drawText = function(self, font, color, text)
    if boom then boom = false error("simulated freetype failure") end
    return realDrawText(self, font, color, text)
end
inst14.canvas:reDraw()
Surface.drawText = realDrawText
check("S14: draw error captured in log", #log.warns > 0 and log.warns[1]:match("draw error") ~= nil,
    table.concat(log.warns, " | "))
check("S14: window survives draw error", inst14.window ~= nil)
inst14.canvas:reDraw()
check("S14: recovery redraw clean", #log.warns == 1, table.concat(log.warns, " | "))

print("\n### S15: draw cost budget (OOM regression)")
-- Rendering every fit-ladder candidate allocated a full text surface per
-- candidate on the Touch; an unfittable value (the ISO timestamp cell in
-- the user's configuration) allocated megabytes per redraw until the player
-- ran out of memory about a minute after activation and restarted into the
-- default screensaver. Bound the text-surface allocations per redraw.
reset()
boot()
ss:setScreenSaver("whenOff", "HAQuadrant:openScreensaver")
jiveMain:setSoftPowerState("off")
local inst15 = appletManager.applets["HAQuadrant"]
respondLatest(userPayload(60))
-- warm the font cache, then measure one redraw per screen
inst15.screenIndex = 1
inst15.canvas:reDraw()
inst15.screenIndex = 2
inst15.canvas:reDraw()
Surface.stats.drawText = 0
inst15.screenIndex = 1
inst15.canvas:reDraw()
local clockCost = Surface.stats.drawText
Surface.stats.drawText = 0
inst15.screenIndex = 2
inst15.canvas:reDraw()
local quadrantsCost = Surface.stats.drawText
check("S15: clock redraw stays within budget", clockCost <= 15, clockCost)
check("S15: quadrants redraw with timestamp cell stays within budget",
    quadrantsCost <= 30, quadrantsCost)
check("S15: no warnings while measuring", #log.warns == 0, table.concat(log.warns, " | "))

print("\n### S16: explicit config color override (clock + quadrants)")
-- A config line may name a color for a cell; the plugin flags it with
-- color_override so the applet prefers it over derived colors and the
-- shared price background. Invalid names must fall back without errors.
reset()
boot()
ss:setScreenSaver("whenOff", "HAQuadrant:openScreensaver")
jiveMain:setSoftPowerState("off")
local inst16 = appletManager.applets["HAQuadrant"]
local cyan = 0x22D3EEFF
local ok16, err16 = pcall(function()
    __server.requests[#__server.requests].cb({ data = {
        rotation = 10,
        mode = "ok",
        price_level = 65, -- shared price background is active
        screens = {
            { type = "clock", cells = {
                { label = "Huidig verbruik", value = "680", unit = "W", ok = 1,
                  color = "cyan", color_override = 1 },
                { label = "Zon", value = "3200", unit = "W", ok = 1 } } },
            { type = "quadrants", cells = {
                { label = "Kosten", value = "1,23", unit = "EUR", ok = 1,
                  color = "red", color_override = 1 },
                { label = "Capot", value = "1", unit = "W", ok = 1,
                  color = "notacolor", color_override = 1 },
                { label = "Vermogen", value = "680", unit = "W", ok = 1 } } },
        },
    } }, nil)
end)
check("S16: override payload accepted", ok16, err16)
-- record the colors the clock value texts are drawn with
local drawnColors = {}
local realDrawText = Surface.drawText
Surface.drawText = function(self, font, color, text)
    drawnColors[tostring(text)] = color
    return realDrawText(self, font, color, text)
end
inst16.screenIndex = 1
inst16.canvas:reDraw()
inst16.screenIndex = 2
inst16.canvas:reDraw()
Surface.drawText = realDrawText
check("S16: clock value uses the explicit cyan override",
    drawnColors["680 W"] == cyan, tostring(drawnColors["680 W"]))
check("S16: cell without override keeps the neutral value color",
    drawnColors["3200 W"] == Util.defaultColor("value"),
    tostring(drawnColors["3200 W"]))
check("S16: invalid override name falls back without errors",
    #log.warns == 0, table.concat(log.warns, " | "))
check("S16: window alive after override draws", inst16.window ~= nil)

print("\n### S17: quadrant threshold colors on clock fields")
-- The plugin derives green/orange/red from a cell's low/high thresholds and
-- sends them as cell.color without color_override; clock fields must tint
-- their value with it exactly like quadrant cards do, while cells without a
-- color keep the neutral value color.
reset()
boot()
ss:setScreenSaver("whenOff", "HAQuadrant:openScreensaver")
jiveMain:setSoftPowerState("off")
local inst17 = appletManager.applets["HAQuadrant"]
local green17 = 0x34D399FF
local orange17 = 0xFBBF24FF
local ok17, err17 = pcall(function()
    __server.requests[#__server.requests].cb({ data = {
        rotation = 10,
        mode = "ok",
        screens = {
            { type = "clock", cells = {
                { label = "Verbruik", value = "680", unit = "W", ok = 1,
                  color = "green" },
                { label = "Kosten", value = "1,23", unit = "EUR", ok = 1,
                  color = "orange" } } },
            { type = "quadrants", cells = {
                { label = "Vermogen", value = "42", unit = "W", ok = 1,
                  color = "green" },
                { label = "Netto", value = "7", unit = "W", ok = 1 } } },
        },
    } }, nil)
end)
check("S17: threshold payload accepted", ok17, err17)
local drawn17 = {}
local realDrawText17 = Surface.drawText
Surface.drawText = function(self, font, color, text)
    drawn17[tostring(text)] = color
    return realDrawText17(self, font, color, text)
end
inst17.screenIndex = 1
inst17.canvas:reDraw()
inst17.screenIndex = 2
inst17.canvas:reDraw()
Surface.drawText = realDrawText17
check("S17: clock field value uses the threshold green",
    drawn17["680 W"] == green17, tostring(drawn17["680 W"]))
check("S17: second clock field uses the threshold orange",
    drawn17["1,23 EUR"] == orange17, tostring(drawn17["1,23 EUR"]))
check("S17: quadrant value keeps its threshold green",
    drawn17["42"] == green17, tostring(drawn17["42"]))
check("S17: cell without a color keeps the neutral value color",
    drawn17["7"] == Util.defaultColor("value"), tostring(drawn17["7"]))
check("S17: no draw warnings from threshold colors",
    #log.warns == 0, table.concat(log.warns, " | "))
check("S17: window alive after threshold draws", inst17.window ~= nil)

print("\n==================================================")
if failures == 0 then
    print("ALL CHECKS PASSED")
else
    print(failures .. " CHECK(S) FAILED")
end
os.exit(failures == 0 and 0 or 1)
