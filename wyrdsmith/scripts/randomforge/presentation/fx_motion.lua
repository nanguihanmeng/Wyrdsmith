-- D82/D83 pure motion helpers. No engine calls, no random, no gameplay state.
--
-- Worn/held motion returns Follower symbol-local 2D offsets; the renderer feeds
-- these to FollowSymbol. Ground motion returns real world-unit offsets that the
-- renderer adds to the item's world position before Transform:SetPosition.
-- The two helper families are deliberately separate so a pixel offset can never
-- be interpreted as a world offset (or vice versa).
local M = {}
local TWO_PI = math.pi * 2

function M.Clamp01(x)
    if x < 0 then
        return 0
    end
    if x > 1 then
        return 1
    end
    return x
end

-- Deterministic phase from a replicated GUID/seed. This is presentation only
-- and intentionally avoids math.random.
function M.SeedPhase(seed, period)
    local n = math.floor(math.abs(seed or 0)) % 977
    return (n / 977) * period
end

-- ---------------------------------------------------------------------------
-- Worn/held motion: symbol-local units, always consumed by FollowSymbol.
-- ---------------------------------------------------------------------------

function M.WeaponAngle(t, profile, seed)
    local period = profile.period or 2.4
    return ((t + M.SeedPhase(seed, period)) / period) * TWO_PI
end

function M.WeaponOffset(t, profile, seed)
    local a = M.WeaponAngle(t, profile, seed)
    local orbit = a * (profile.orbit_turns or 1) + ((math.floor(math.abs(seed or 0)) % 11) / 11) * TWO_PI
    local x = (profile.ox or 0) + math.cos(orbit) * (profile.rx or 0)
    local y = (profile.oy or 0) + math.sin(a) * (profile.ay or 0) + math.sin(orbit) * (profile.ry or 0)
    return x, y, 0
end

-- Short tail samples the same local path at a small time delay. `history` is
-- ordered oldest -> newest and holds at most `max_count` entries.
function M.PushHistory(history, when, x, y, max_age, max_count)
    local n = #history
    if n > 0 and when < history[n].t then
        -- Never let a clock adjustment reverse the ring buffer.
        while #history > 0 do
            table.remove(history, #history)
        end
        n = 0
    end
    if n == 0 or when > history[n].t + 0.0005 then
        history[#history + 1] = { t = when, x = x, y = y }
    end
    while #history > 0 and (when - history[1].t) > (max_age or 0.3) do
        table.remove(history, 1)
    end
    while #history > (max_count or 12) do
        table.remove(history, 1)
    end
    return history
end

function M.SampleTrail(history, when)
    if history == nil or #history == 0 then
        return nil
    end
    if when <= history[1].t then
        return history[1].x, history[1].y
    end
    for i = 2, #history do
        local b = history[i]
        if b.t >= when then
            local a = history[i - 1]
            local span = b.t - a.t
            local f = span > 0 and (when - a.t) / span or 1
            return a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f
        end
    end
    local last = history[#history]
    return last.x, last.y
end

-- Returns sweep progress 0..1 during the short sweep, otherwise nil.
function M.ArmorSweep(t, profile, seed)
    local period = profile.period or 4.0
    local sweep = profile.sweep or 0.7
    local local_t = (t + M.SeedPhase(seed, period)) % period
    if local_t >= sweep then
        return nil
    end
    return local_t / sweep
end

function M.ArmorPoint(progress, index, count, profile)
    local lead = 0.30
    local denom = math.max(count - 1, 1)
    local u = M.Clamp01(progress * (1 + lead) - ((index - 1) / denom) * lead)
    local dx = (-(profile.w or 20) * 0.5) + (profile.w or 20) * u
    local dy = (-(profile.h or 20) * 0.5) + (profile.h or 20) * u
    local tilt = profile.tilt or 0
    local c, s = math.cos(tilt), math.sin(tilt)
    local x = (profile.ox or 0) + dx * c - dy * s
    local y = (profile.oy or 0) + dx * s + dy * c
    local fade = math.sin(math.pi * u)
    local scale = (profile.point_scale or 0.06) * (0.72 + 0.28 * fade)
    return x, y, scale, fade
end

-- ---------------------------------------------------------------------------
-- Ground motion: real world units. Never passed to FollowSymbol and never
-- derived from the worn profile's symbol offsets.
-- ---------------------------------------------------------------------------

function M.GroundWeaponOffset(t, ground, seed)
    local period = ground.period or 3.2
    local a = ((t + M.SeedPhase(seed, period)) / period) * TWO_PI
    local x = math.cos(a) * (ground.orbit or 0.34)
    local y = (ground.height or 0.55) + math.sin(a) * (ground.bob or 0.05)
    return x, y, 0
end

-- Ground armour uses its own intermittent sweep window, independent of the
-- worn 0.7s sweep, so the two presentation types do not share a motion.
function M.GroundArmorSweep(t, ground, seed)
    local period = ground.period or 4.0
    local sweep = ground.sweep or 0.8
    local local_t = (t + M.SeedPhase(seed, period)) % period
    if local_t >= sweep then
        return nil
    end
    return local_t / sweep
end

-- Returns a world-unit offset from the item's transform origin. The sweep runs
-- low-to-high across a short local band; it is not a full-character recolour.
function M.GroundArmorPoint(progress, index, count, ground)
    local lead = 0.25
    local denom = math.max(count - 1, 1)
    local u = M.Clamp01(progress * (1 + lead) - ((index - 1) / denom) * lead)
    local x = (u - 0.5) * (ground.w or 0.9)
    local y = (ground.height or 0.5) + (0.5 - u) * (ground.h or 0.9)
    local fade = math.sin(math.pi * u)
    local scale = (ground.scale or 0.054) * (0.7 + 0.3 * fade)
    return x, y, scale, fade
end

return M
