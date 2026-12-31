local Sprite = require("randomforge/presentation/star_sprite")

local M = {}
local TURN = 2 * math.pi
local BAND_TILT = { 53 * math.pi / 180, -58 * math.pi / 180 }

local function counts(density)
    return math.ceil(7 * density), math.ceil(4 * density), math.ceil(4 * density)
end

function M.SpriteCount(density)
    local gems, sparks, links = counts(density)
    return 2 * (gems + sparks + links)
end

function M.Resize(group, density)
    local gems, sparks, links = counts(density)
    group.gems = group.gems or {}
    group.sparks = group.sparks or {}
    group.links = group.links or {}
    Sprite.Resize(group, group.gems, "gem", gems * 2)
    Sprite.Resize(group, group.sparks, "spark", sparks * 2)
    Sprite.Resize(group, group.links, "thread", links * 2)
end

local function band_position(profile, index, theta)
    local depth = math.sin(theta)
    local radius = 72 + profile.w * (index == 1 and 1.35 or 0.98)
    local x = radius * math.cos(theta)
    local y = profile.oy - (index == 1 and 49 or 55) + x * math.tan(BAND_TILT[index]) * 0.69
    -- Project the front and back halves to slightly different screen arcs.
    return x + depth * (index == 1 and 25 or -27), y + depth * 16, depth
end

local function update_stars(group, pool, index, phase, seconds, gem)
    local count = #pool / 2
    for i = 1, count do
        local inst = pool[(index - 1) * count + i]
        local x, y, depth = band_position(group.profile, index, phase + TURN * (i - 1) / count)
        local pulse = 0.5 + 0.5 * math.sin(seconds * 3 + i * 2.2 + index)
        Sprite.Follow(inst, group, x, y, depth)
        Sprite.Star(
            inst,
            (gem and 0.84 or 0.48) * (0.85 + pulse * 0.28),
            0.49 + 0.51 * pulse,
            i + index * 2 + seconds * 0.18
        )
    end
end

local function update_links(group, index, phase, seconds)
    local count = #group.links / 2
    local a, b = group.band_start, group.band_end
    local spacing = TURN / count
    for i = 1, count do
        local theta = phase + (i - 1) * spacing
        a.x, a.y, a.depth = band_position(group.profile, index, theta + 0.10)
        b.x, b.y, b.depth = band_position(group.profile, index, theta + spacing * 0.45)
        Sprite.Thread(group.links[(index - 1) * count + i], group, a, b, 0.17 + 0.37 * math.sin(seconds + i) ^ 2)
    end
end

function M.Update(group, seconds)
    group.band_start = group.band_start or {}
    group.band_end = group.band_end or {}
    for index = 1, 2 do
        local phase = seconds * (index == 1 and 0.62 or -0.53) + group.phase * 0.17 + index
        update_stars(group, group.gems, index, phase, seconds, true)
        update_stars(group, group.sparks, index, phase + 0.21, seconds, false)
        update_links(group, index, phase, seconds)
    end
end

return M
