-- Minimal stand-in for the Loop library's oo.class, sufficient for
-- module(..., oo.class) and oo.class(_M, Base).
local oo = {}

function oo.class(_M, super)
    _M = _M or {}
    setmetatable(_M, { __index = super })
    return _M
end

return oo
