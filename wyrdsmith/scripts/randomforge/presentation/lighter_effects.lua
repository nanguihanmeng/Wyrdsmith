local M = {}
local held_flames = {
    shadow = "rf_lighter_shadow_flame",
    lunar = "rf_lighter_lunar_flame",
}

function M.ClearHeldFlame(item)
    for _, flame in ipairs(item.fires or {}) do
        flame:Remove()
    end
    item.fires = nil
    item._rf_lighter_held_flame = nil
end

function M.SetHeldFlame(item, wearer, affinity)
    local current = item._rf_lighter_held_flame
    local flames = item.fires
    if flames == nil or wearer == nil then
        item._rf_lighter_held_flame = nil
        return
    end
    local variant = held_flames[affinity]
    if variant == (current and current.prefab) then
        return
    end

    -- Keep the skin's native FX list and the current light-range setting
    -- so swapping skill branches does not require re-equipping the lighter.
    local original = current and current.original
    if original == nil then
        original = {}
        for i, flame in ipairs(flames) do
            original[i] = flame.prefab
        end
    end
    local first = flames[1]
    local range = first ~= nil and first._lightrange ~= nil and first._lightrange:value() or 1
    M.ClearHeldFlame(item)

    item._rf_lighter_held_flame = variant and { prefab = variant, original = original } or nil
    item.fires = {}
    for _, prefab in ipairs(variant and { variant } or original) do
        local flame = SpawnPrefab(prefab)
        flame.entity:SetParent(wearer.entity)
        flame.entity:AddFollower()
        flame.Follower:FollowSymbol(wearer.GUID, "swap_object", flame.fx_offset_x, flame.fx_offset_y, 0)
        flame:AttachLightTo(wearer)
        flame:SetLightRange(range)
        if variant ~= nil then
            flame:ListenForEvent("onremove", function()
                flame:Remove()
            end, item)
        end
        item.fires[#item.fires + 1] = flame
    end
end

function M.Contact(player, target, origin)
    local point = target:GetPosition()
    origin = origin or player:GetPosition()
    local dx, dz = point.x - origin.x, point.z - origin.z
    local distance = math.sqrt(dx * dx + dz * dz)
    local rotation = player.Transform:GetRotation()
    if distance > 0.001 then
        rotation = math.atan2(-dz, dx) * RADIANS
    else
        dx, dz, distance = math.cos(rotation * DEGREES), -math.sin(rotation * DEGREES), 1
    end
    -- Match the near edge of the collision radius used to resolve melee range.
    local radius = target:GetPhysicsRadius(0.5)
    local _, height, _, has_lighter = player.AnimState:GetSymbolPosition("swap_object", 56, -40, 0)
    point.x = point.x - dx * radius / distance
    point.z = point.z - dz * radius / distance
    point.y = math.max(point.y + 0.35, has_lighter and height or origin.y + 0.75)
    return point, rotation
end

local function spawn_fx(animation, point, rotation)
    local fx = SpawnPrefab("rf_lighter_" .. animation .. "_fx")
    if fx ~= nil then
        fx.Transform:SetPosition(point:Get())
        fx.Transform:SetRotation(rotation or 0)
    end
    return fx
end

function M.Hit(mode, point, rotation, full_burn)
    spawn_fx(full_burn and "shadow_full" or mode, point, rotation)
    local sound = SpawnPrefab("rf_lighter_impact_sound")
    if sound ~= nil then
        sound.Transform:SetPosition(point:Get())
        sound.SoundEmitter:PlaySound("wyrdsmith_lighter/impact/" .. mode, "impact")
    end
end

function M.Splash(point)
    spawn_fx("splash", Vector3(point.x, point.y + 0.65, point.z))
end

return M
