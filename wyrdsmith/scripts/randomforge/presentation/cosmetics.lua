-- D82/D83: presentation ownership and lifecycle for ultimate quality/strength.
--
-- Server side only decides *which* replicated profile a player currently wears
-- and writes a small set of net variables once per equipment change. All motion
-- is created locally by randomforge/presentation/glint_render; no trail is broadcast and no
-- gameplay/save/RNG/Light/Sound path is touched here.
--
-- Budgeting is client-side. The server keeps at most one carrier per qualified
-- online owner (and at most three slots per carrier); there is no global
-- first-come-first-served cap, no visibility priority and no eviction loop.
--
-- Existing forged records are read through State.Read, so old q8s10 items show
-- the new look without migration or re-rolling.

local Rules = require("randomforge/equipment/quality_rules")
local State = require("randomforge/equipment/identity_state")
local Profiles = require("randomforge/presentation/fx_profiles")
local Render = require("randomforge/presentation/glint_render")

local M = {
    version = "ultimate-appearance-2.0",
    hit_interval = 0.35,
    carriers = {},
    carrier_count = 0,
}

local E = rawget(_G, "EQUIPSLOTS") or EQUIPSLOTS or { HANDS = "hands", HEAD = "head", BODY = "body" }

local function server()
    return TheWorld ~= nil and TheWorld.ismastersim == true
end

local function dedicated()
    return TheNet ~= nil and TheNet:IsDedicated()
end

local function valid(inst)
    return inst ~= nil and type(inst.IsValid) == "function" and inst:IsValid()
end

function M.Eligible(item)
    if item == nil or not valid(item) or Rules.Adapter(item.prefab) == nil then
        return false
    end
    local q, s = State.Read(item)
    return q == 8 and s == 10 and not item:HasTag("broken")
end

local function head_anchor_code(item)
    return item:HasTag("fullhelm_hat") and 1 or 0
end

local function equipped(inv, slot)
    if inv == nil or type(inv.GetEquippedItem) ~= "function" then
        return nil
    end
    return inv:GetEquippedItem(slot)
end

local function slot_items(owner)
    local inv = owner.components and owner.components.inventory
    if inv == nil then
        return nil
    end
    return {
        weapon = equipped(inv, E.HANDS),
        head = equipped(inv, E.HEAD),
        body = equipped(inv, E.BODY),
    }
end

local function recorded(item)
    if item == nil or not valid(item) or Rules.Adapter(item.prefab) == nil then
        return false
    end
    local q, s = State.Read(item)
    return q == 8 and s == 10
end

local function has_record(owner)
    local s = slot_items(owner)
    if s == nil then
        return false
    end
    if recorded(s.weapon) then
        local a = Rules.Adapter(s.weapon.prefab)
        if a == "weapon" or a == "hybrid" then
            return true
        end
    end
    if recorded(s.head) and Rules.Adapter(s.head.prefab) == "fixed_armor" then
        return true
    end
    if recorded(s.body) and Rules.Adapter(s.body.prefab) == "fixed_armor" then
        return true
    end
    return false
end

local function collect(owner)
    local s = slot_items(owner)
    if s == nil then
        return nil
    end
    local result = {}
    if M.Eligible(s.weapon) and not s.weapon:HasTag("activeprojectile") then
        local a = Rules.Adapter(s.weapon.prefab)
        if a == "weapon" or a == "hybrid" then
            result.weapon = s.weapon
        end
    end
    if M.Eligible(s.head) and Rules.Adapter(s.head.prefab) == "fixed_armor" then
        result.head = s.head
    end
    if M.Eligible(s.body) and Rules.Adapter(s.body.prefab) == "fixed_armor" then
        result.body = s.body
    end
    return result
end

function M.HasAny(owner)
    local c = collect(owner)
    return c ~= nil and (c.weapon ~= nil or c.head ~= nil or c.body ~= nil)
end

-- A legal record may remain equipped while broken or temporarily ineligible.
-- A single low-frequency reconcile per owner is kept alive in that state so
-- repair/rebind resumes without a per-item poll. It is not a carrier budget
-- queue: carrier count is bounded by the number of actually online owners.
local function ensure_watch(owner)
    if owner._rf_fx_tick == nil then
        owner._rf_fx_tick = owner:DoPeriodicTask(1, function(inst)
            M.ReconcileOwner(inst)
        end)
    end
end

local function stop_watch(owner)
    if owner._rf_fx_tick ~= nil then
        owner._rf_fx_tick:Cancel()
        owner._rf_fx_tick = nil
    end
end

local function detach_carrier(owner)
    local c = M.carriers[owner]
    M.carriers[owner] = nil
    if c ~= nil then
        if M.carrier_count > 0 then
            M.carrier_count = M.carrier_count - 1
        end
        if valid(c) then
            c:Remove()
        end
    end
end

function M.ReleaseCarrier(owner)
    detach_carrier(owner)
    if valid(owner) then
        stop_watch(owner)
        if owner._rf_fx_removed ~= nil then
            owner:RemoveEventCallback("onremove", owner._rf_fx_removed)
            owner:RemoveEventCallback("ms_becameghost", owner._rf_fx_removed)
            owner._rf_fx_removed = nil
        end
        owner._rf_fx_profiles = nil
    end
end

function M.EnsureCarrier(owner)
    if not server() or not valid(owner) then
        return nil
    end
    local c = M.carriers[owner]
    if valid(c) then
        return c
    end
    if c ~= nil then
        M.carriers[owner] = nil
        if M.carrier_count > 0 then
            M.carrier_count = M.carrier_count - 1
        end
    end
    c = SpawnPrefab("rf_ultimate_fxcarrier")
    if c == nil then
        return nil
    end
    c.persists = false
    if c.entity ~= nil and owner.entity ~= nil then
        c.entity:SetParent(owner.entity)
    end
    M.carriers[owner] = c
    M.carrier_count = M.carrier_count + 1
    owner._rf_fx_profiles = nil
    -- A carrier can be detached while a record is broken and recreated after
    -- repair; never leave the previous onremove/ghost callback behind.
    if owner._rf_fx_removed ~= nil then
        owner:RemoveEventCallback("onremove", owner._rf_fx_removed)
        owner:RemoveEventCallback("ms_becameghost", owner._rf_fx_removed)
    end
    owner._rf_fx_removed = function()
        M.ReleaseCarrier(owner)
    end
    owner:ListenForEvent("onremove", owner._rf_fx_removed)
    owner:ListenForEvent("ms_becameghost", owner._rf_fx_removed)
    return c
end

function M.ReconcileOwner(owner)
    if not server() or not valid(owner) or not owner.isplayer then
        return
    end
    if owner:HasTag("playerghost") then
        M.ReleaseCarrier(owner)
        return
    end
    if not has_record(owner) then
        M.ReleaseCarrier(owner)
        return
    end
    -- Keep watching while a q8s10 item is broken/ineligible. The carrier stays
    -- but publishes zero slots, so the client tears down its local groups and a
    -- repair/landing restores them on the next tick without carrier churn.
    ensure_watch(owner)
    local c = collect(owner) or {}
    local carrier = M.EnsureCarrier(owner)
    if carrier == nil or not valid(carrier) then
        return
    end
    local weapon = c.weapon and Profiles.Get(c.weapon.prefab)
    local head = c.head and Profiles.Get(c.head.prefab)
    local body = c.body and Profiles.Get(c.body.prefab)
    local anchor = c.head ~= nil and head_anchor_code(c.head) or 0
    local weapon_id = weapon and weapon.id or 0
    local head_id = head and head.id or 0
    local body_id = body and body.id or 0
    local previous = owner._rf_fx_profiles
    if
        previous ~= nil
        and previous.weapon == weapon_id
        and previous.head == head_id
        and previous.body == body_id
        and previous.headanchor == anchor
    then
        -- The 1s watch must not rewrite net variables when nothing changed.
        return
    end
    local phase = (owner.GUID or 0) % 251
    carrier:SetVisual(owner, weapon_id, head_id, body_id, anchor, phase)
    owner._rf_fx_profiles = {
        weapon = weapon_id,
        head = head_id,
        body = body_id,
        headanchor = anchor,
    }
end

function M.OnEquipped(item, data)
    local owner = data and data.owner
    owner = owner or (item.components.inventoryitem and item.components.inventoryitem.owner)
    if owner ~= nil then
        item._rf_fx_owner = owner
        M.ReconcileOwner(owner)
    end
end

function M.OnUnequipped(item, data)
    local owner = data and data.owner
    owner = owner or item._rf_fx_owner
    item._rf_fx_owner = nil
    if owner ~= nil then
        M.ReconcileOwner(owner)
    end
end

-- Ground registration is a client concern. A low-tier item pruned by
-- PruneGround, or an item whose identity arrives late, must be able to come back
-- from the next randomforge_dirty; do not rely on the initial 15s probe alone.
local function client_ground_dirty(item)
    if dedicated() then
        return
    end
    if not valid(item) then
        Render.UnregisterGroundItem(item)
        return
    end
    local q, s = State.Read(item)
    if q == 8 and s == 10 then
        Render.RegisterGroundItem(item)
    elseif item._rf_state_entity ~= nil then
        Render.UnregisterGroundItem(item)
    elseif item._rf_ground_probe == nil then
        item._rf_ground_probe = item:DoTaskInTime(5, function(inst)
            inst._rf_ground_probe = nil
            M.PruneGround(inst, 1)
        end)
    end
end

function M.OnItemDirty(item)
    if not dedicated() then
        client_ground_dirty(item)
    end
    if not server() then
        return
    end
    local current = item.components.inventoryitem and item.components.inventoryitem.owner or nil
    local previous = item._rf_fx_owner
    if current ~= previous then
        item._rf_fx_owner = current
        if previous ~= nil and previous ~= current then
            M.ReconcileOwner(previous)
        end
    end
    if current ~= nil then
        M.ReconcileOwner(current)
    elseif previous ~= nil then
        M.ReconcileOwner(previous)
    end
end

function M.OnItemRemoved(item)
    local owner = item._rf_fx_owner
    item._rf_fx_owner = nil
    if owner ~= nil then
        M.ReconcileOwner(owner)
    end
end

-- Compatibility name used by earlier call sites/tests; the per-item effect is
-- now a player carrier, not a dedicated network FX child.
function M.RefreshHeld(item)
    if item == nil then
        return
    end
    if server() then
        M.OnItemDirty(item)
    end
end

function M.OnHit(attacker, data)
    local item = data and data.weapon
    local target = data and data.target
    local adapter = item and Rules.Adapter(item.prefab)
    if
        (adapter ~= "weapon" and adapter ~= "hybrid")
        or not M.Eligible(item)
        or target == nil
        or not target:IsValid()
        or target == attacker
        or data.redirected ~= nil
        or (data.damageresolved or 0) <= 0
    then
        return
    end
    local now = GetTime()
    if now < (attacker._rf_next_hit_glint or 0) then
        return
    end
    attacker._rf_next_hit_glint = now + M.hit_interval
    local fx = SpawnPrefab("rf_ultimate_hitfx")
    if fx ~= nil then
        local x, y, z = target.Transform:GetWorldPosition()
        fx.Transform:SetPosition(x, y + 0.65, z)
    end
end

function M.InstallPlayer(player)
    if player._rf_cosmetic_player then
        return
    end
    player._rf_cosmetic_player = true
    if server() then
        player:ListenForEvent("onhitother", M.OnHit)
        -- Item events precede the native inventory slot write/clear. Player
        -- events follow it, so a sole q8s10 item needs no second item to wake FX.
        player:ListenForEvent("equip", M.ReconcileOwner)
        player:ListenForEvent("unequip", M.ReconcileOwner)
        -- Load/repair ordering may equip before all components exist. These are
        -- bounded probes, not a permanent per-item poll.
        player:DoTaskInTime(0, function(inst)
            M.ReconcileOwner(inst)
        end)
        player:DoTaskInTime(1, function(inst)
            M.ReconcileOwner(inst)
        end)
        player:DoTaskInTime(3, function(inst)
            M.ReconcileOwner(inst)
        end)
    end
end

function M.InstallItem(item)
    if item._rf_cosmetic_item then
        return
    end
    item._rf_cosmetic_item = true
    item:ListenForEvent("randomforge_dirty", M.OnItemDirty)
    if server() then
        item:ListenForEvent("equipped", M.OnEquipped)
        item:ListenForEvent("unequipped", M.OnUnequipped)
        item:ListenForEvent("onthrown", M.OnItemDirty)
        item:ListenForEvent("on_landed", M.OnItemDirty)
        item:ListenForEvent("ondropped", M.OnItemDirty)
        item:ListenForEvent("onputininventory", M.OnItemDirty)
        item:ListenForEvent("onremove", M.OnItemRemoved)
    end
    if not dedicated() then
        Render.RegisterGroundItem(item)
        item:DoTaskInTime(5, function(inst)
            M.PruneGround(inst, 1)
        end)
        item:ListenForEvent("onremove", function(inst)
            Render.UnregisterGroundItem(inst)
        end)
    end
end

-- Ground glints are only worth tracking for items that actually carry q8s10.
-- Three bounded probes drop low/no-identity items after 15s; a later
-- randomforge_dirty re-registers them. Broken q8s10 items stay registered so a
-- repair resumes without a special event.
function M.PruneGround(item, attempt)
    if dedicated() then
        return
    end
    if not valid(item) then
        Render.UnregisterGroundItem(item)
        return
    end
    if item._rf_state_entity == nil then
        if (attempt or 1) < 3 then
            item:DoTaskInTime(5, function(inst)
                M.PruneGround(inst, (attempt or 1) + 1)
            end)
        else
            Render.UnregisterGroundItem(item)
        end
        return
    end
    local q, s = State.Read(item)
    if q == nil then
        -- The state entity may exist but still be unbound/unknown. Treat it like
        -- "no identity yet" and keep the same bounded 15s window.
        if (attempt or 1) < 3 then
            item:DoTaskInTime(5, function(inst)
                M.PruneGround(inst, (attempt or 1) + 1)
            end)
        else
            Render.UnregisterGroundItem(item)
        end
    elseif q ~= 8 or s ~= 10 then
        Render.UnregisterGroundItem(item)
    end
end

-- Kept for old callers. Ground presentation is now one shared, budgeted local
-- pass rather than a periodic task on every forged item.
function M.GroundStep(item)
    if item ~= nil and not dedicated() then
        Render.RefreshGround()
    end
end

function M.RefreshGround(item)
    if not dedicated() then
        if item ~= nil then
            Render.RegisterGroundItem(item)
        end
        Render.RefreshGround()
    end
end

return M
