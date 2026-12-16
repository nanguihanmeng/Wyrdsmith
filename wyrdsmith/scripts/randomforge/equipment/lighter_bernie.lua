local Config = require("randomforge/equipment/lighter_rules")
local State = require("randomforge/equipment/lighter_state")
local Burn = require("randomforge/equipment/lighter_burn")

local M = {}

local function alive(inst)
    return inst ~= nil and inst:IsValid() and inst.components.health ~= nil and not inst.components.health:IsDead()
end

function M.ClearGuard(player)
    if player ~= nil then
        player._rf_lighter_guard = nil
    end
end

function M.InstallPlayer(player)
    if player._rf_lighter_guard_installed then
        return
    end
    player._rf_lighter_guard_installed = true
    player:ListenForEvent("unequip", function(_, data)
        if data.item ~= nil and data.item.prefab == "lighter" then
            M.ClearGuard(player)
        end
    end)
    player:ListenForEvent("death", M.ClearGuard)
end

local function armed(bernie)
    local leader = bernie.bernieleader
    if not alive(leader) or leader.prefab ~= "willow" then
        return nil
    end
    local item = leader.components.inventory:GetEquippedItem(EQUIPSLOTS.HANDS)
    if item ~= nil and item.prefab == "lighter" and State.Record(item) ~= nil and not State.IsEmpty(item) then
        return leader, item
    end
end

function M.InstallBernie(bernie)
    local health, combat = bernie.components.health, bernie.components.combat
    local on_leader_changed = bernie.onLeaderChanged
    if
        health == nil
        or combat == nil
        or type(combat.GetAttacked_Internal) ~= "function"
        or type(on_leader_changed) ~= "function"
        or combat._rf_lighter_guard_installed
    then
        return
    end
    combat._rf_lighter_guard_installed = true
    bernie.onLeaderChanged = function(inst, leader)
        local previous = inst.bernieleader
        if
            previous ~= nil
            and previous ~= leader
            and previous._rf_lighter_guard ~= nil
            and previous._rf_lighter_guard.bernie == inst
        then
            previous._rf_lighter_guard = nil
        end
        return on_leader_changed(inst, leader)
    end
    bernie:ListenForEvent("onhitother", function(_, event)
        local leader, item = armed(bernie)
        if
            leader == nil
            or not event.from_doattack
            or (event.damageresolved or 0) <= 0
            or not Burn.GetMark(event.target, leader, item)
        then
            return
        end
        local now = GetTime()
        if (leader._rf_lighter_guard_ready or 0) <= now then
            leader._rf_lighter_guard_ready = now + Config.guard_cooldown
            leader._rf_lighter_guard = { bernie = bernie, expires = now + Config.guard_time }
        end
    end)
    local original, modifier = combat.GetAttacked_Internal, health.deltamodifierfn
    local direct
    combat.GetAttacked_Internal = function(self, attacker, damage, weapon, stimuli, special, from_attack)
        if not from_attack or not alive(attacker) or combat:IsAlly(attacker) or attacker:HasTag("player") then
            return original(self, attacker, damage, weapon, stimuli, special, from_attack)
        end
        local before = direct
        direct = attacker
        local ok, result = pcall(original, self, attacker, damage, weapon, stimuli, special, from_attack)
        direct = before
        if not ok then
            error(result, 0)
        end
        return result
    end
    health.deltamodifierfn = function(inst, amount, overtime, cause, ignore_invincible, afflicter, ignore_absorb)
        if modifier ~= nil then
            amount = modifier(inst, amount, overtime, cause, ignore_invincible, afflicter, ignore_absorb)
        end
        if amount < 0 and not overtime and direct ~= nil and afflicter == direct then
            local leader = armed(bernie)
            local guard = leader ~= nil and leader._rf_lighter_guard or nil
            if guard ~= nil and guard.bernie == bernie and guard.expires > GetTime() then
                leader._rf_lighter_guard = nil
                amount = amount + math.min(-amount * Config.guard_ratio, Config.guard_limit)
            end
        end
        return amount
    end
end

return M
