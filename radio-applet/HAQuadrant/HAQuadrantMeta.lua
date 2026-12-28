local oo            = require("loop.simple")
local AppletMeta    = require("jive.AppletMeta")
local appletManager = appletManager
-- The module() + oo.class sandbox resolves globals against the superclass,
-- not _G, so globals used inside functions must be captured here as locals.
local pcall         = pcall
local require       = require

module(...)
oo.class(_M, AppletMeta)

function jiveVersion(meta)
    return 1, 1
end

function defaultSettings(meta)
    -- No sensor data is ever stored in radio settings/flash
    return {}
end

function registerApplet(meta)
end

function configureApplet(meta)
    -- Register defensively: if the localized title is unavailable, fall back
    -- to a hardcoded name so a strings problem cannot skip registration and
    -- silently delist the applet from the Touch Screensavers list.
    local ok, title = pcall(function() return meta:string("HA_QUADRANT") end)
    if not ok or not title then
        title = "HA Quadrant"
    end
    local function register()
        appletManager:callService(
            "addScreenSaver",
            title,
            "HAQuadrant",
            "openScreensaver",
            _,
            _,
            90,
            "closeScreensaver"
        )
    end
    register()
    -- Retry once shortly after boot in case the ScreenSavers service was not
    -- ready yet; addScreenSaver is idempotent for the same key.
    local okTimer, Timer = pcall(require, "jive.ui.Timer")
    if okTimer and Timer then
        Timer(10000, register, true):start()
    end
end
