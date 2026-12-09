-- Server-authoritative display values for the native line tooltip.
-- The rf_item_state identity is untouched; this module only exposes
-- ephemeral, read-only numbers sampled through the native component getters.
local G = rawget(_G, "GLOBAL") or _G
local Rules = require("randomforge/equipment/quality_rules")
local State = require("randomforge/equipment/identity_state")
local PlanarEffect = require("randomforge/equipment/planar_effect")

local M = {}
local NAMESPACE = "wyrdsmith_ui"
local F_DAMAGE, F_ABSORPTION, F_PLANAR, F_PLANAR_DAMAGE = 1, 2, 4, 8
local MAX_DIST_SQ = 36

M.FLAG_DAMAGE = F_DAMAGE
M.FLAG_ABSORPTION = F_ABSORPTION
M.FLAG_PLANAR = F_PLANAR

local function now()
    local f = rawget(_G, "GetTime") or G.GetTime
    return type(f) == "function" and f() or 0
end

local function finite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

-- Limbo is a valid state for inventory, equipped and container-held items, so
-- it must not be treated as "invalid" here. Only the no-owner ground case
-- checks limbo.
local function valid_entity(inst)
    if inst == nil or type(inst.IsValid) ~= "function" or not inst:IsValid() then
        return false
    end
    return true
end

local function in_limbo(inst)
    return type(inst.IsInLimbo) == "function" and inst:IsInLimbo()
end

local function valid_state(item)
    local ok, q = pcall(State.Read, item)
    return ok and q ~= nil
end

local function read_damage(item, owner)
    local weapon = item.components and item.components.weapon
    if weapon == nil or type(weapon.GetDamage) ~= "function" then
        return nil
    end
    -- This is the same getter used by the combat path. It must not attack and
    -- its return value must not be rescaled or rounded here.
    local ok, value = pcall(weapon.GetDamage, weapon, owner, nil)
    if not ok or not finite(value) or value < 0 then
        return nil
    end
    return value
end

local function read_absorption(item)
    local armor = item.components and item.components.armor
    if armor == nil or type(armor.GetAbsorption) ~= "function" then
        return nil
    end
    local ok, value = pcall(armor.GetAbsorption, armor, nil, nil)
    if not ok or not finite(value) then
        return nil
    end
    -- GetAbsorption is already a fraction. Values outside 0..1 are not
    -- percentages to be guessed at; they are invalid.
    if value < 0 or value > 1 then
        return nil
    end
    return value
end

local function read_planar(item, channel, getter)
    local component = item.components and item.components[channel]
    if component == nil or type(component[getter]) ~= "function" then
        return nil
    end
    local ok, value = pcall(component[getter], component)
    if not ok or not finite(value) or value <= 0 then
        return nil
    end
    return value
end

local function pack_values(damage, absorption, planar, planar_damage)
    local flags = 0
    if damage ~= nil then
        flags = flags + F_DAMAGE
    end
    if absorption ~= nil then
        flags = flags + F_ABSORPTION
    end
    if planar ~= nil then
        flags = flags + F_PLANAR
    end
    if planar_damage ~= nil then
        flags = flags + F_PLANAR_DAMAGE
    end
    return flags
end

function M.Sample(player, item)
    local damage = read_damage(item, player)
    local absorption = read_absorption(item)
    local planar = read_planar(item, "planardefense", "GetDefense")
    local planar_damage = read_planar(item, "planardamage", "GetDamage")
    local defense = item.components and item.components.planardefense
    local identity = item.components and item.components.rf_identity
    local unscaled_defense = 0
    if
        planar ~= nil
        and identity ~= nil
        and not PlanarEffect.DefenseEnabled(identity.record)
        and type(defense.GetBaseDefense) == "function"
        and type(defense.GetMultiplier) == "function"
    then
        unscaled_defense = defense:GetBaseDefense() * defense:GetMultiplier()
    end
    return {
        item = item,
        damage = damage,
        refine = State.ReadRefine(item),
        refine2 = State.ReadRefine(item, 2),
        refine3 = State.ReadRefine(item, 3),
        absorption = absorption,
        planar = planar,
        planar_damage = planar_damage,
        unscaled_defense = unscaled_defense,
        flags = pack_values(damage, absorption, planar, planar_damage),
    }
end

local function is_player(inst)
    return inst ~= nil and type(inst.HasTag) == "function" and inst:HasTag("player")
end

local function within_reach(player, inst)
    if inst == nil or type(player.GetDistanceSqToInst) ~= "function" then
        return false
    end
    local ok, dist = pcall(player.GetDistanceSqToInst, player, inst)
    return ok and finite(dist) and dist <= MAX_DIST_SQ
end

local function container_opened_by(container, player)
    local comp = container.components and container.components.container
    if comp ~= nil and type(comp.IsOpenedBy) == "function" then
        local ok, opened = pcall(comp.IsOpenedBy, comp, player)
        if ok and opened then
            return true
        end
    end
    if type(container.IsOpenedBy) == "function" then
        local ok, opened = pcall(container.IsOpenedBy, container, player)
        if ok and opened then
            return true
        end
    end
    return false
end

local function ground_allowed(player, item)
    -- Limbo only invalidates an item with no ownership chain (e.g. a stale
    -- ground reference). Held/equipped/container items never reach here.
    if in_limbo(item) then
        return false
    end
    return within_reach(player, item)
end

local function item_relation(player, item)
    local inv = item.components and item.components.inventoryitem
    if inv == nil then
        return ground_allowed(player, item)
    end

    -- GetGrandOwner walks nested backpacks and returns the player for anything
    -- in the requester's inventory/equipment, or the container at the top of
    -- the chain for chests and other opened containers.
    if type(inv.GetGrandOwner) ~= "function" then
        return false
    end
    local ok, grand = pcall(inv.GetGrandOwner, inv)
    if not ok then
        return false
    end

    if grand == nil then
        return ground_allowed(player, item)
    end
    if grand == player then
        return true
    end
    if is_player(grand) then
        return false
    end

    local container = grand.components and grand.components.container
    if container ~= nil then
        if not container_opened_by(grand, player) then
            return false
        end
        return within_reach(player, grand)
    end
    return false
end

function M.ValidateTarget(player, item)
    if not valid_entity(player) or not valid_entity(item) then
        return false
    end
    if item.components == nil then
        return false
    end
    if not valid_state(item) then
        return false
    end
    return item_relation(player, item)
end

local function get_mod_rpc(name)
    local f = rawget(_G, "GetModRPC") or G.GetModRPC
    if type(f) ~= "function" then
        return nil
    end
    local ok, rpc = pcall(f, NAMESPACE, name)
    return ok and rpc or nil
end

local function get_client_rpc(name, userid)
    local f = rawget(_G, "GetClientModRPC") or G.GetClientModRPC
    if type(f) ~= "function" then
        return nil
    end
    local ok, rpc = pcall(f, NAMESPACE, name, userid)
    return ok and rpc or nil
end

local function send_server(name, ...)
    local f = rawget(_G, "SendModRPCToServer") or G.SendModRPCToServer
    local rpc = get_mod_rpc(name)
    if type(f) == "function" and rpc ~= nil then
        f(rpc, ...)
    end
end

local function send_client(name, userid, ...)
    local f = rawget(_G, "SendModRPCToClient") or G.SendModRPCToClient
    local rpc = get_client_rpc(name, userid)
    if type(f) == "function" and rpc ~= nil then
        f(rpc, userid, ...)
    end
end

function M.EnsureSnapshot(player)
    local snap = player._rf_ui_snapshot
    if valid_entity(snap) then
        return snap
    end
    local spawn = rawget(_G, "SpawnPrefab") or G.SpawnPrefab
    if type(spawn) ~= "function" then
        return nil
    end
    local ok, created = pcall(spawn, "rf_display_state")
    if not ok or created == nil then
        return nil
    end
    player._rf_ui_snapshot = created
    created._rf_ui_player = player
    if type(created.SetOwner) == "function" then
        created:SetOwner(player)
    end
    local function cleanup()
        if player._rf_ui_snapshot == created then
            player._rf_ui_snapshot = nil
        end
        if valid_entity(created) and type(created.Remove) == "function" then
            created:Remove()
        end
        if type(player.RemoveEventCallback) == "function" then
            pcall(player.RemoveEventCallback, player, "onremove", cleanup)
        end
    end
    if type(player.ListenForEvent) == "function" then
        player:ListenForEvent("onremove", cleanup)
    end
    return created
end

local function notify_client(player, snapshot)
    if player == nil or player.userid == nil then
        return
    end
    send_client("refresh", player.userid, snapshot)
end

function M.Serve(player, item)
    if not M.ValidateTarget(player, item) then
        return false
    end
    local t = now()
    local last = player._rf_ui_last_request
    if finite(last) and t - last < 0.25 then
        return false
    end
    player._rf_ui_last_request = t
    local values = M.Sample(player, item)
    local snapshot = M.EnsureSnapshot(player)
    if snapshot ~= nil and type(snapshot.SetSnapshot) == "function" then
        -- SetSnapshot rewrites item, every value and flags together so a new
        -- target can never inherit a stale flag from the previous item.
        snapshot:SetSnapshot(
            item,
            values.damage,
            values.absorption,
            values.planar,
            values.flags,
            values.refine,
            values.planar_damage,
            values.unscaled_defense,
            values.refine2,
            values.refine3
        )
        notify_client(player, snapshot)
    end
    if player == (rawget(_G, "ThePlayer") or G.ThePlayer) then
        M._local = values
    end
    return true
end

function M.AcceptSnapshot(snapshot)
    if valid_entity(snapshot) then
        M._snapshot = snapshot
    end
end

-- Only clear the reference that still belongs to this snapshot. A removal can
-- arrive after a replacement has already been accepted.
function M.ReleaseSnapshot(snapshot)
    if snapshot ~= nil and M._snapshot == snapshot then
        M._snapshot = nil
    end
end

function M.Request(item)
    if not valid_entity(item) or not valid_state(item) then
        return false
    end
    local player = rawget(_G, "ThePlayer") or G.ThePlayer
    if player == nil then
        return false
    end
    local t = now()
    local world = rawget(_G, "TheWorld") or G.TheWorld

    -- A changed player/world (or a clock that went backwards after a shard
    -- transition) must not inherit the previous throttle window or cached
    -- snapshot. Reset before recording the new identity.
    if M._client_player ~= player or M._client_world ~= world or (finite(M._client_time) and t < M._client_time) then
        M.Reset()
        M._client_player = player
        M._client_world = world
    end

    -- The local host samples directly. Sending the same request to the server
    -- as well would run Serve twice for one target change.
    if world ~= nil and world.ismastersim then
        local served = M.Serve(player, item)
        if served then
            M._client_item = item
            M._client_time = t
            M._client_pending = nil
        end
        return served
    end

    -- A target change inside the 0.5s window is throttled, but the next tick
    -- after the window is allowed to retry it once. The UI calls Request every
    -- frame, so this is a bounded retry rather than an unbounded RPC loop.
    if finite(M._client_time) and t - M._client_time < 0.5 then
        M._client_pending = item
        return false
    end
    M._client_item = item
    M._client_time = t
    M._client_pending = nil
    send_server("request", item)
    return true
end

local function nv_value(var)
    if var == nil or type(var.value) ~= "function" then
        return nil
    end
    local ok, value = pcall(var.value, var)
    return ok and value or nil
end

local function read_snapshot(item)
    local snap = M._snapshot
    if not valid_entity(snap) then
        return nil
    end
    local owner = nv_value(snap._rf_ui_owner)
    local target = nv_value(snap._rf_ui_item)
    local player = rawget(_G, "ThePlayer") or G.ThePlayer
    if owner == nil or target == nil or owner ~= player or target ~= item then
        return nil
    end
    local flags = nv_value(snap._rf_ui_flags) or 0
    local damage = flags % 2 >= 1 and nv_value(snap._rf_ui_damage) or nil
    local absorption = math.floor(flags / 2) % 2 == 1 and nv_value(snap._rf_ui_absorption) or nil
    local planar = math.floor(flags / 4) % 2 == 1 and nv_value(snap._rf_ui_planar) or nil
    local planar_damage = math.floor(flags / 8) % 2 == 1 and nv_value(snap._rf_ui_planar_damage) or nil
    return {
        item = target,
        flags = flags,
        damage = damage,
        refine = nv_value(snap._rf_ui_refine),
        refine2 = nv_value(snap._rf_ui_refine2),
        refine3 = nv_value(snap._rf_ui_refine3),
        absorption = absorption,
        planar = planar,
        planar_damage = planar_damage,
        unscaled_defense = nv_value(snap._rf_ui_unscaled_defense) or 0,
        snapshot = true,
    }
end

function M.Get(item)
    if not valid_entity(item) then
        return nil
    end
    local snapshot = read_snapshot(item)
    if snapshot ~= nil then
        return snapshot
    end
    local local_values = M._local
    if local_values ~= nil and local_values.item == item then
        return local_values
    end
    return nil
end

function M.Reset()
    M._snapshot = nil
    M._local = nil
    M._client_item = nil
    M._client_time = nil
    M._client_pending = nil
    M._client_player = nil
    M._client_world = nil
end

function M.Init(env)
    env = env or {}
    local add = env.AddModRPCHandler or rawget(_G, "AddModRPCHandler") or G.AddModRPCHandler
    if type(add) ~= "function" then
        error("wyrdsmith_ui: AddModRPCHandler is unavailable")
    end
    -- Registration failure is a real error, not a silently unavailable feature.
    add(NAMESPACE, "request", function(player, item)
        M.Serve(player, item)
    end)

    local add_client = env.AddClientModRPCHandler or rawget(_G, "AddClientModRPCHandler") or G.AddClientModRPCHandler
    if type(add_client) == "function" then
        add_client(NAMESPACE, "refresh", function(snapshot)
            M.AcceptSnapshot(snapshot)
        end)
    end
    M.rpc_ready = true
end

return M
