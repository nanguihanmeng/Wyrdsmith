local Sprite = require("randomforge/presentation/star_sprite")
local Bands = require("randomforge/presentation/armor_star_bands")

local M = {}
local TURN = 2 * math.pi
local HELMET = { gems = 9, sparks = 7, links = 6, speed = 0.73 }
local GROUND = { gems = 5, sparks = 4, links = 0, speed = 0.82 }

local function layout(group)
    return group.kind == "ground" and GROUND or HELMET
end

local function worn_body(group)
    return group.kind ~= "ground" and group.slot == "body"
end

function M.SpriteCount(group, density)
    if worn_body(group) then
        return Bands.SpriteCount(density)
    end
    local config = layout(group)
    return math.ceil(config.gems * density) + math.ceil(config.sparks * density) + math.ceil(config.links * density)
end

function M.Resize(group, density)
    if worn_body(group) then
        Bands.Resize(group, density)
        return
    end
    local config = layout(group)
    group.gems = group.gems or {}
    group.sparks = group.sparks or {}
    group.links = group.links or {}
    group.nodes = group.nodes or {}
    Sprite.Resize(group, group.gems, "gem", math.ceil(config.gems * density))
    Sprite.Resize(group, group.sparks, "spark", math.ceil(config.sparks * density))
    Sprite.Resize(group, group.links, "thread", math.ceil(config.links * density))
    for i = #group.nodes + 1, #group.gems do
        group.nodes[i] = {}
    end
end

local function helmet_position(profile, _, angle, is_gem)
    local x, depth = math.cos(angle), math.sin(angle)
    local radius = (profile.w * 4.1 + 20) * (is_gem and 1 or 1.10)
    -- Both head symbols use a low build origin. The crown climbs to the
    -- highest part of the helmet before tracing a tilted ellipse.
    local crown = -230 - profile.h * 3.0
    return x * radius, crown + depth * radius * 0.31 + x * radius * 0.15, depth
end

local function ground_position(profile, progress, angle)
    local depth = math.sin(angle)
    return math.cos(angle) * profile.w * 0.55, profile.height + (progress - 0.5) * profile.h * 0.60, depth
end

local function update_stars(group, pool, seconds, motion, is_gem, x0, y0, z0)
    local crown = group.slot == "head"
    local ground = x0 ~= nil
    local profile = ground and group.profile.ground or group.profile
    local position = ground and ground_position or helmet_position
    for i, inst in ipairs(pool) do
        local progress = (i - 0.5) / #pool
        local angle = motion + (is_gem and 0 or 0.41) + progress * TURN * (crown and 1 or 1.55)
        local x, y, depth = position(profile, progress, angle, is_gem)
        if ground then
            inst.Transform:SetPosition(x0 + x, y0 + y, z0 + depth * profile.w * 0.27)
            inst.AnimState:SetFinalOffset(depth >= 0 and 2 or -2)
        else
            Sprite.Follow(inst, group, x, y, depth)
        end
        if is_gem then
            local node = group.nodes[i]
            node.x, node.y, node.depth = x, y, depth
        end

        local major = is_gem and (i - 1) % 3 == 0
        local pulse = 0.5 + 0.5 * math.sin(seconds * (2.2 + (i % 4) * 0.64) + i * 2.4)
        local size = major and 0.92 or (is_gem and 0.68 or 0.39)
        local hue = i * 0.83 + seconds * 0.28 + (crown and 2.15 or 0.5)
        Sprite.Star(
            inst,
            size * (0.85 + pulse * 0.33 + depth * 0.12),
            (is_gem and 0.46 or 0.05) + pulse * (is_gem and 0.54 or 0.83),
            hue
        )
    end
end

local function update_links(group, seconds)
    local count = #group.gems
    for i, inst in ipairs(group.links) do
        local a = math.floor((i - 1) * count / #group.links) + 1
        local b = (a % count) + 1
        local pulse = 0.5 + 0.5 * math.sin(seconds * 1.6 + i * 2.3)
        Sprite.Thread(inst, group, group.nodes[a], group.nodes[b], pulse ^ 1.8 * 0.74)
    end
end

function M.Update(group, seconds)
    if worn_body(group) then
        Bands.Update(group, seconds)
        return
    end
    local x, y, z
    if group.kind == "ground" then
        x, y, z = group.item.Transform:GetWorldPosition()
    end
    local motion = seconds * layout(group).speed + group.phase * 0.17
    update_stars(group, group.gems, seconds, motion, true, x, y, z)
    update_stars(group, group.sparks, seconds, motion + 0.35, false, x, y, z)
    update_links(group, seconds)
end

return M
