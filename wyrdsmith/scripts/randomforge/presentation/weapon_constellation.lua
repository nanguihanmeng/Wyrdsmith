local Sprite = require("randomforge/presentation/star_sprite")

local M = {}
local TURN = 2 * math.pi
local GOLDEN_ANGLE = math.pi * (3 - math.sqrt(5))
local GOLD = { { 1, 0.74, 0.29 }, { 1, 0.49, 0.19 }, { 1, 0.88, 0.53 }, { 1, 0.63, 0.22 } }

local function counts(group, density)
    local ground = group.kind == "ground"
    return math.ceil((ground and 6 or 10) * density), math.ceil((ground and 10 or 18) * density)
end

function M.SpriteCount(group, density)
    local gems, sparks = counts(group, density)
    return gems + sparks
end

function M.Resize(group, density)
    local gems, sparks = counts(group, density)
    group.gems = group.gems or {}
    group.sparks = group.sparks or {}
    Sprite.Resize(group, group.gems, "gem", gems)
    Sprite.Resize(group, group.sparks, "spark", sparks)
end

local function held_position(group, progress, angle, lane)
    local profile = group.profile
    local grip = profile.grip
    local radius = profile.radius * grip.spread * (0.62 + 0.49 * math.sin(progress * math.pi)) * lane
    local depth = math.sin(angle)
    local x = profile.tip_x * progress ^ grip.curve + math.cos(angle) * radius
    local y = grip.tail_y * (1 - progress) - profile.reach * progress
    return x, y + depth * radius * 0.56, depth
end

local function ground_position(profile, progress, angle, lane)
    local radius = profile.orbit * (0.85 + progress * 0.55) * lane
    local depth = math.sin(angle)
    return math.cos(angle) * radius, profile.height * (0.20 + progress * 0.95) + depth * profile.bob, depth
end

local function update_lane(group, pool, seconds, gems, x0, y0, z0, anchor)
    local ground = x0 ~= nil
    local orbit = group.profile.ground
    local speed = ground and TURN / orbit.period or 1.55
    local motion = seconds * speed * (gems and 1 or -1.23) + group.phase * 0.17
    local lane = gems and 0.86 or 1.32
    for i, inst in ipairs(pool) do
        local progress = (i - 0.5) / #pool
        local angle = motion + i * GOLDEN_ANGLE + progress * TURN * 0.5
        local pulse = 0.5 + 0.5 * math.sin(seconds * (2.15 + (i % 5) * 0.48) + i * GOLDEN_ANGLE)
        local x, y, depth
        if ground then
            x, y, depth = ground_position(orbit, progress, angle, lane)
            inst.Transform:SetPosition(x0 + x, y0 + y, z0 + depth * orbit.orbit * 0.52)
            inst.AnimState:SetFinalOffset(depth >= 0 and 2 or -2)
        else
            x, y, depth = held_position(group, progress, angle, lane)
            Sprite.Follow(inst, group, x, y, depth, anchor)
        end
        local size = (gems and 0.80 or 0.46) * (ground and 1 or group.profile.grip.size)
        Sprite.Star(
            inst,
            size * (0.79 + 0.46 * pulse + 0.12 * depth),
            (gems and 0.58 or 0.14) + (gems and 0.42 or 0.86) * pulse ^ 1.6,
            i * 0.81 + seconds * 0.50 + group.phase * 0.031,
            GOLD
        )
    end
end

local function parry_anchor(group)
    local anchor = group.profile.grip.parry_anchor
    if anchor == nil then
        return nil
    end
    local anim = group.owner.AnimState
    -- The native shield parry clips contain swap_shield. Idle and run
    -- draw the held shield using lantern_overlay.
    if
        anim:IsCurrentAnimation("shieldparry_pre")
        or anim:IsCurrentAnimation("shieldparry_loop")
        or anim:IsCurrentAnimation("shieldparryblock")
        or anim:IsCurrentAnimation("shieldparry_pst")
    then
        return anchor
    end
end

function M.Update(group, seconds)
    local x, y, z, anchor
    if group.kind == "ground" then
        x, y, z = group.item.Transform:GetWorldPosition()
    else
        anchor = parry_anchor(group)
    end
    update_lane(group, group.gems, seconds, true, x, y, z, anchor)
    update_lane(group, group.sparks, seconds, false, x, y, z, anchor)
end

return M
