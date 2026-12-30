-- Owns the client-local lifetime and budget for ultimate equipment effects.
-- A server carrier replicates only owner, equipped profiles and phase.
local Armor = require("randomforge/presentation/armor_constellation")
local Weapon = require("randomforge/presentation/weapon_constellation")
local Profiles = require("randomforge/presentation/fx_profiles")
local State = require("randomforge/equipment/identity_state")

local M = {
    active_limit = 8,
    sprite_limit = 128,
    ground_limit = 3,
    max_distance_sq = Profiles.max_distance_sq,
    groups = {},
    ticker = nil,
    ground_items = setmetatable({}, { __mode = "k" }),
}

local FRAME = FRAMES or (1 / 30)

local function client_render()
    return TheNet == nil or not TheNet:IsDedicated()
end

local function valid(inst)
    return inst ~= nil and type(inst.IsValid) == "function" and inst:IsValid()
end

local function local_entity()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false
    return inst
end

local function is_broken(item)
    if item:HasTag("broken") then
        return true
    end
    local anim = item.AnimState
    return anim ~= nil and type(anim.IsCurrentAnimation) == "function" and anim:IsCurrentAnimation("broken")
end

function M.IsQualifiedItem(item)
    if item == nil or not valid(item) then
        return false
    end
    local q, s = State.Read(item)
    if q ~= 8 or s ~= 10 then
        return false
    end
    if is_broken(item) then
        return false
    end
    local inv = item.replica and item.replica.inventoryitem
    if inv ~= nil and type(inv.IsHeld) == "function" and inv:IsHeld() then
        return false
    end
    if type(item.IsInLimbo) == "function" and item:IsInLimbo() then
        return false
    end
    return true
end

local function owner_visible(owner)
    return valid(owner) and not owner:HasTag("playerghost") and owner.entity ~= nil and owner.entity:IsVisible()
end

local function distance_to_player(inst)
    local player = rawget(_G, "ThePlayer") or ThePlayer
    if player == nil or not valid(player) then
        return 0
    end
    if inst == player then
        return 0
    end
    if type(inst.GetDistanceSqToInst) ~= "function" then
        return 0
    end
    return inst:GetDistanceSqToInst(player)
end

function M.GroupVisible(g)
    if g.kind == "ground" then
        local item = g.item
        if not valid(item) or is_broken(item) then
            return false
        end
        if type(item.IsInLimbo) == "function" and item:IsInLimbo() then
            return false
        end
        local inv = item.replica and item.replica.inventoryitem
        if inv ~= nil and type(inv.IsHeld) == "function" and inv:IsHeld() then
            return false
        end
        if item.entity == nil or not item.entity:IsVisible() then
            return false
        end
        return distance_to_player(item) <= M.max_distance_sq
    end
    if not owner_visible(g.owner) then
        return false
    end
    return distance_to_player(g.owner) <= M.max_distance_sq
end

local function update_group(g)
    if not M.GroupVisible(g) then
        M.Suspend(g)
        M.RefreshBudget()
        return
    end
    g.effect.Update(g, GetTime())
end

local function effect_for(g)
    return g.profile.kind == "weapon" and Weapon or Armor
end

function M.Activate(g, density)
    if g.density ~= density then
        g.effect = effect_for(g)
        g.effect.Resize(g, density)
        g.density = density
    end
    if not g.active then
        g.driver = local_entity()
        g.active = true
        g.effect.Update(g, GetTime())
        g.task = g.driver:DoPeriodicTask(FRAME * 2, function()
            update_group(g)
        end)
    end
end

function M.Suspend(g)
    if g == nil or not g.active then
        return
    end
    g.task:Cancel()
    g.driver:Remove()
    g.effect.Resize(g, 0)
    g.task, g.driver, g.effect, g.density = nil, nil, nil, nil
    g.active = false
end

function M.DestroyGroup(g)
    if g == nil then
        return
    end
    M.Suspend(g)
    if M.groups[g.key] == g then
        M.groups[g.key] = nil
    end
end

local function key_distance(g)
    if g.kind == "ground" then
        return distance_to_player(g.item)
    end
    return distance_to_player(g.owner)
end

function M.RefreshBudget()
    local list = {}
    for _, g in pairs(M.groups) do
        if M.GroupVisible(g) then
            list[#list + 1] = g
        end
    end
    table.sort(list, function(a, b)
        local da, db = key_distance(a), key_distance(b)
        if da == db then
            return a.key < b.key
        end
        return da < db
    end)
    local selected, remaining = {}, M.sprite_limit
    -- Give each nearby group its minimum before adding detail to the closest.
    for i = 1, math.min(#list, M.active_limit) do
        local g = list[i]
        local cost = effect_for(g).SpriteCount(g, 0.5)
        if cost > remaining then
            break
        end
        selected[g] = 0.5
        remaining = remaining - cost
    end
    for _, g in ipairs(list) do
        if selected[g] then
            local effect = effect_for(g)
            local extra = effect.SpriteCount(g, 1) - effect.SpriteCount(g, 0.5)
            if extra <= remaining then
                selected[g] = 1
                remaining = remaining - extra
            end
        end
    end
    for _, g in pairs(M.groups) do
        if not selected[g] then
            M.Suspend(g)
        elseif g.active and g.density > selected[g] then
            M.Activate(g, selected[g])
        end
    end
    for g, density in pairs(selected) do
        M.Activate(g, density)
    end
    M.EnsureTicker()
end

function M.EnsureTicker()
    if not client_render() then
        return
    end
    local any = false
    for _ in pairs(M.groups) do
        any = true
        break
    end
    if not any then
        for _ in pairs(M.ground_items) do
            any = true
            break
        end
    end
    if any and M.ticker == nil and TheWorld ~= nil and type(TheWorld.DoPeriodicTask) == "function" then
        M.ticker = TheWorld:DoPeriodicTask(1, function()
            M.RefreshBudget()
            M.RefreshGround()
        end)
    elseif not any and M.ticker ~= nil then
        M.ticker:Cancel()
        M.ticker = nil
    end
end

function M.ClearCarrier(carrier)
    local doomed = {}
    for _, g in pairs(M.groups) do
        if g.carrier == carrier then
            doomed[#doomed + 1] = g
        end
    end
    for _, g in ipairs(doomed) do
        M.DestroyGroup(g)
    end
    M.RefreshBudget()
end

function M.OnCarrierRemoved(carrier)
    M.ClearCarrier(carrier)
end

-- Net variables can replicate in a different order than the carrier itself.
-- Retry a bounded number of times and let rffx_dirty restart the same path;
-- never rely on being the listen-host client.
local function retry_owner_bind(carrier)
    if not valid(carrier) then
        return
    end
    if carrier._rf_owner_retry_task ~= nil then
        return
    end
    local attempts = carrier._rf_owner_retry or 0
    if attempts >= 20 then
        carrier._rf_owner_retry = nil
        M.ClearCarrier(carrier)
        return
    end
    carrier._rf_owner_retry = attempts + 1
    carrier._rf_owner_retry_task = carrier:DoTaskInTime(0.1, function(inst)
        inst._rf_owner_retry_task = nil
        M.RefreshCarrier(inst)
    end)
end

function M.RefreshCarrier(carrier)
    if not client_render() or not valid(carrier) then
        return
    end
    local owner = carrier._owner ~= nil and carrier._owner:value() or nil
    if owner == nil or not valid(owner) then
        retry_owner_bind(carrier)
        return
    end
    carrier._rf_owner_retry = nil
    local phase = carrier._phase ~= nil and carrier._phase:value() or 0
    local head_anchor = (carrier._headanchor ~= nil and carrier._headanchor:value() == 1) and "headbase_hat"
        or "swap_hat"
    local ids = {
        weapon = carrier._weapon ~= nil and carrier._weapon:value() or 0,
        head = carrier._head ~= nil and carrier._head:value() or 0,
        body = carrier._body ~= nil and carrier._body:value() or 0,
    }
    local anchors = { weapon = "swap_object", head = head_anchor, body = "swap_body" }
    for _, slot in ipairs({ "weapon", "head", "body" }) do
        local id = ids[slot]
        local key = tostring(carrier.GUID) .. ":" .. slot
        local p = (id ~= nil and id > 0) and Profiles.ById(id) or nil
        local anchor = p and p.grip and p.grip.anchor or anchors[slot]
        local g = M.groups[key]
        if p == nil then
            if g ~= nil then
                M.DestroyGroup(g)
            end
        elseif g == nil or g.profile ~= p or g.owner ~= owner or g.anchor ~= anchor then
            if g ~= nil then
                M.DestroyGroup(g)
            end
            g = {
                key = key,
                kind = slot == "weapon" and "weapon" or "armor",
                slot = slot,
                owner = owner,
                carrier = carrier,
                profile = p,
                anchor = anchor,
                phase = phase,
            }
            M.groups[key] = g
        else
            g.phase = phase
        end
    end
    M.EnsureTicker()
    M.RefreshBudget()
end

function M.RegisterGroundItem(item)
    if not client_render() or item == nil then
        return
    end
    M.ground_items[item] = true
    M.RefreshGround()
end

function M.UnregisterGroundItem(item)
    if item == nil then
        return
    end
    M.ground_items[item] = nil
    local key = "ground:" .. tostring(item.GUID)
    local g = M.groups[key]
    if g ~= nil then
        M.DestroyGroup(g)
    end
    M.RefreshBudget()
end

function M.RefreshGround()
    if not client_render() then
        return
    end
    local candidates, stale, known_low = {}, {}, {}
    for item in pairs(M.ground_items) do
        if not valid(item) then
            stale[#stale + 1] = item
        else
            local q, s = State.Read(item)
            local p = Profiles.Get(item.prefab)
            if q ~= nil and (q ~= 8 or s ~= 10) then
                -- Keep the registry self-cleaning even if a dirty event was
                -- missed; no-identity items still use the bounded prune path.
                known_low[#known_low + 1] = item
            elseif
                q == 8
                and s == 10
                and p ~= nil
                and not is_broken(item)
                and not (type(item.IsInLimbo) == "function" and item:IsInLimbo())
            then
                local inv = item.replica and item.replica.inventoryitem
                local held = inv ~= nil and type(inv.IsHeld) == "function" and inv:IsHeld()
                if
                    not held
                    and item.entity ~= nil
                    and item.entity:IsVisible()
                    and distance_to_player(item) <= M.max_distance_sq
                then
                    candidates[#candidates + 1] = { item = item, p = p, d = distance_to_player(item) }
                end
            end
        end
    end
    for _, item in ipairs(stale) do
        M.ground_items[item] = nil
    end
    for _, item in ipairs(known_low) do
        M.ground_items[item] = nil
    end
    table.sort(candidates, function(a, b)
        if a.d == b.d then
            return a.item.GUID < b.item.GUID
        end
        return a.d < b.d
    end)
    local wanted = {}
    for i = 1, math.min(#candidates, M.ground_limit) do
        local c = candidates[i]
        local key = "ground:" .. tostring(c.item.GUID)
        wanted[key] = true
        local g = M.groups[key]
        if g == nil then
            g = { key = key, kind = "ground", item = c.item, profile = c.p, phase = (c.item.GUID or 0) % 255 }
            M.groups[key] = g
        end
    end
    local doomed = {}
    for key, g in pairs(M.groups) do
        if g.kind == "ground" and not wanted[key] then
            doomed[#doomed + 1] = g
        end
    end
    for _, g in ipairs(doomed) do
        M.DestroyGroup(g)
    end
    M.EnsureTicker()
    M.RefreshBudget()
end

function M.Reset()
    for _, g in pairs(M.groups) do
        M.Suspend(g)
    end
    M.groups = {}
    M.ground_items = setmetatable({}, { __mode = "k" })
    if M.ticker ~= nil then
        M.ticker:Cancel()
        M.ticker = nil
    end
end

function M.GroupCount()
    local n = 0
    for _ in pairs(M.groups) do
        n = n + 1
    end
    return n
end

function M.ActiveCount()
    local n = 0
    for _, g in pairs(M.groups) do
        if g.active then
            n = n + 1
        end
    end
    return n
end

return M
