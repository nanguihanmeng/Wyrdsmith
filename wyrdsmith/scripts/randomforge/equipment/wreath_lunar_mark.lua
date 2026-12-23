local Rules = require("randomforge/equipment/wreath_rules")
local M = {}
local NAME = "rf_wreath_lunar_mark"

local function player_owned(attacker)
    -- Abigail and ordinary followers share the player's mark benefit.
    for _ = 1, 4 do
        if attacker == nil or not attacker:IsValid() then
            return false
        end
        if attacker:HasTag("player") then
            return not attacker:HasTag("playerghost")
        end
        local follower = attacker.components.follower
        attacker = attacker._playerlink or (follower ~= nil and follower:GetLeader() or nil)
    end
    return false
end

function M.Apply(data, bonuses)
    local target = data ~= nil and data.target or nil
    if
        target == nil
        or not target:IsValid()
        or data.redirected
        or (data.damageresolved or 0) <= 0
        or target.components.combat == nil
        or target.components.health == nil
        or target.components.health:IsDead()
        or bonuses.lunar_vulnerability <= 0
    then
        return
    end
    local old = target:GetDebuff(NAME)
    if old ~= nil then
        local vulnerability = old._rf_lunar_vulnerability
        if vulnerability ~= nil and vulnerability > bonuses.lunar_vulnerability then
            return
        elseif vulnerability ~= bonuses.lunar_vulnerability then
            target:RemoveDebuff(NAME)
        end
    end
    target:AddDebuff(NAME, NAME, bonuses)
end

local function refresh(inst)
    if inst._rf_lunar_task ~= nil then
        inst._rf_lunar_task:Cancel()
    end
    inst._rf_lunar_task = inst:DoTaskInTime(Rules.lunar_mark_duration, function()
        inst.components.debuff:Stop()
    end)
end

local function cleanup(inst)
    local state = inst._rf_lunar_state
    if state == nil then
        return
    end
    inst._rf_lunar_state = nil
    if inst._rf_lunar_task ~= nil then
        inst._rf_lunar_task:Cancel()
        inst._rf_lunar_task = nil
    end
    state.combat.externaldamagetakenmultipliers:RemoveModifier(inst)
    if state.combat.GetAttacked_Internal == state.wrapper then
        state.combat.GetAttacked_Internal = state.original
    end
end

function M.Install(inst)
    local debuff = inst.components.debuff
    debuff:SetAttachedFn(function(_, target, _, _, bonuses)
        if bonuses == nil then
            -- Let native registration finish before discarding an old save entry.
            inst:DoTaskInTime(0, function()
                debuff:Stop()
            end)
            return
        end
        local combat = target.components.combat
        local state = { combat = combat, original = combat.GetAttacked_Internal }
        inst._rf_lunar_state = state
        inst._rf_lunar_vulnerability = bonuses.lunar_vulnerability
        -- DST applies this source to regular damage before adding special damage.
        combat.externaldamagetakenmultipliers:SetModifier(inst, 1 + bonuses.lunar_vulnerability)
        state.wrapper = function(self, attacker, damage, weapon, stimuli, special, ...)
            if
                inst._rf_lunar_state == state
                and player_owned(attacker)
                and ((damage or 0) > 0 or (special ~= nil and next(special) ~= nil))
            then
                -- Any player or player-owned follower qualifies. Inventory mutates special damage during absorption.
                local copy = {}
                for kind, amount in pairs(special or {}) do
                    copy[kind] = amount
                end
                copy.planar = (copy.planar or 0) + bonuses.lunar_team_planar
                special = copy
            end
            return state.original(self, attacker, damage, weapon, stimuli, special, ...)
        end
        combat.GetAttacked_Internal = state.wrapper
        refresh(inst)
    end)
    debuff:SetExtendedFn(function()
        refresh(inst)
    end)
    debuff:SetDetachedFn(function()
        cleanup(inst)
        inst:Remove()
    end)
    inst:ListenForEvent("onremove", cleanup)
end

return M
