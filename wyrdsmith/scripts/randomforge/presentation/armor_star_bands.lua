local Sprite = require("randomforge/presentation/star_sprite")

local M = {}
local TURN = 2 * math.pi
local BAND_TILT = { 53 * math.pi / 180, -58 * math.pi / 180 }
local WING_BRIGHTNESS = 0.8
local WING_COLORS = { { 0.64, 0.79, 1 }, { 0.54, 0.92, 1 }, { 0.79, 0.66, 1 } }
-- In swap_body pixels. Each outline runs along the upper edge, around
-- the tip and back along the lower edge, leaving the root open.
local WING_OUTLINES = {
    { { 83, -104 }, { 132, -143 }, { 212, -161 }, { 291, -147 }, { 231, -121 }, { 163, -122 }, { 99, -98 } },
    { { 99, -86 }, { 157, -105 }, { 221, -91 }, { 255, -55 }, { 199, -62 }, { 157, -83 }, { 105, -76 } },
    { { 96, -62 }, { 136, -64 }, { 177, -39 }, { 209, 0 }, { 162, -20 }, { 125, -46 }, { 90, -51 } },
}

local function counts(density)
    return math.ceil(7 * density), math.ceil(4 * density), math.ceil(4 * density), math.ceil(6 * density)
end

function M.SpriteCount(density)
    local gems, sparks, links, feathers = counts(density)
    return 2 * (gems + sparks + links) + 6 * (feathers + math.ceil(2 * density))
end

function M.Resize(group, density)
    local gems, sparks, links, feathers = counts(density)
    group.gems = group.gems or {}
    group.sparks = group.sparks or {}
    group.links = group.links or {}
    group.wings = group.wings or {}
    group.wing_links = group.wing_links or {}
    Sprite.Resize(group, group.gems, "gem", gems * 2)
    Sprite.Resize(group, group.sparks, "spark", sparks * 2)
    Sprite.Resize(group, group.links, "thread", links * 2)
    Sprite.Resize(group, group.wings, "spark", feathers * 6)
    Sprite.Resize(group, group.wing_links, "thread", math.ceil(2 * density) * 6)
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

local function wing_position(outline, progress, scale, offset)
    local segment = math.min(math.floor(progress) + 1, #outline - 1)
    local blend = progress - segment + 1
    local a, b = outline[segment], outline[segment + 1]
    return (a[1] + (b[1] - a[1]) * blend + offset) * scale, a[2] + (b[2] - a[2]) * blend
end

local function update_wings(group, seconds)
    local count = #group.wings / 6
    local links = #group.wing_links / 6
    local sway = 1 + 0.035 * math.sin(seconds * 1.9 + group.phase * 0.17)
    local offset = group.profile.w - 26
    local a, b = group.band_start, group.band_end
    for wing = 1, 6 do
        local outline = WING_OUTLINES[(wing - 1) % 3 + 1]
        local side = wing <= 3 and -1 or 1
        local scale = sway * side
        for i = 1, count do
            local progress = (i - 1) / (count - 1) * (#outline - 1)
            local x, y = wing_position(outline, progress, scale, offset)
            local pulse = 0.5 + 0.5 * math.sin(seconds * 2.6 + wing + i * 1.8)
            local inst = group.wings[(wing - 1) * count + i]
            Sprite.Follow(inst, group, x, y, 0)
            Sprite.Star(
                inst,
                0.68 + 0.11 * pulse,
                (0.71 + 0.29 * pulse) * WING_BRIGHTNESS,
                i + wing + seconds * 0.14,
                WING_COLORS
            )
        end
        for i = 1, links do
            local segment = i == 1 and 0.7 or 3.25
            a.x, a.y = wing_position(outline, segment, scale, offset)
            b.x, b.y = wing_position(outline, segment + 1.65, scale, offset)
            a.depth, b.depth = 0, 0
            Sprite.Thread(group.wing_links[(wing - 1) * links + i], group, a, b, 0.29 * WING_BRIGHTNESS)
        end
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
    update_wings(group, seconds)
end

return M
