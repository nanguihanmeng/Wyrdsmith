local PlanarRules = require("randomforge/equipment/planar_rules")
local Refine = require("randomforge/refinement/slot_rules")
local M = { key = "rf_identity.planar_defense" }
local DAMAGE_KEY = "rf_identity.planar_damage"
local REFINE_KEY = "rf_identity.meteor_planar"
function M.Enabled(record)
    return type(record) == "table"
        and type(record.versions) == "table"
        and record.versions.planar_defense == PlanarRules.version
end
function M.DefenseEnabled(record)
    return M.Enabled(record) or Refine.Find(record, "rocky") ~= nil
end
local function valid(component)
    return component == nil
        or (
            type(component.AddMultiplier) == "function"
            and type(component.RemoveMultiplier) == "function"
            and type(component.GetDefense) == "function"
        )
end
function M.CanApply(identity)
    return not M.DefenseEnabled(identity.record) or valid(identity.inst.components.planardefense)
end
local function remove_multiplier(identity, field, key)
    local state = identity[field]
    if state ~= nil then
        state.component:RemoveMultiplier(identity.inst, key)
        identity[field] = nil
    end
end

local function apply_multiplier(identity, field, key, component, factor)
    local state = identity[field]
    if state ~= nil and state.component ~= component then
        remove_multiplier(identity, field, key)
    end
    if component == nil then
        return true
    end
    if type(component.AddMultiplier) ~= "function" or type(component.RemoveMultiplier) ~= "function" then
        return false
    end
    component:AddMultiplier(identity.inst, factor, key)
    identity[field] = { component = component }
    return true
end

function M.Remove(identity)
    remove_multiplier(identity, "_planar_effect", M.key)
    remove_multiplier(identity, "_planar_damage_effect", DAMAGE_KEY)
    identity._planar_pending = nil
end

local function remove_refinement(identity, channel)
    local state = identity._planar_refine and identity._planar_refine[channel]
    if state == nil then
        return
    end
    identity._planar_refine[channel] = nil
    local inst, component = identity.inst, state.component
    component:RemoveBonus(inst, REFINE_KEY)
    if state.created and inst.components[channel] == component then
        if channel == "planardamage" then
            remove_multiplier(identity, "_planar_damage_effect", DAMAGE_KEY)
        else
            remove_multiplier(identity, "_planar_effect", M.key)
        end
        local base = channel == "planardamage" and component:GetBaseDamage() or component:GetBaseDefense()
        if base == 0 and component.externalbonuses:IsEmpty() and component.externalmultipliers:IsEmpty() then
            inst:RemoveComponent(channel)
        end
    end
end

function M.RemoveRefinement(identity)
    remove_refinement(identity, "planardamage")
    remove_refinement(identity, "planardefense")
end

local function apply_refinement(identity, channel, bonus)
    local inst = identity.inst
    if bonus == nil then
        remove_refinement(identity, channel)
        return true
    end
    local component = inst.components[channel]
    identity._planar_refine = identity._planar_refine or {}
    local state = identity._planar_refine[channel]
    if state ~= nil and state.component ~= component then
        remove_refinement(identity, channel)
        state = nil
    end
    local created = component == nil
    if created then
        inst:AddComponent(channel)
        component = inst.components[channel]
    end
    if component == nil or type(component.AddBonus) ~= "function" or type(component.RemoveBonus) ~= "function" then
        if created and component ~= nil then
            inst:RemoveComponent(channel)
        end
        return false
    end
    identity._planar_refine[channel] = state or { component = component, created = created }
    component:AddBonus(inst, bonus, REFINE_KEY)
    return true
end

function M.Apply(identity, factor)
    local inst = identity.inst
    if inst.prefab == "lighter" then
        -- The lighter's damage getter owns its affinity and refined planar
        -- damage. Clean up only the modifiers previously installed by us.
        M.Remove(identity)
        M.RemoveRefinement(identity)
        return true
    end
    local intact = not inst:HasTag("broken")
    local _, attack_bonus = Refine.PlanarBonus(intact and Refine.Find(identity.record, "lunar") or nil)
    local _, defense_bonus = Refine.PlanarBonus(intact and Refine.Find(identity.record, "rocky") or nil)
    -- Native bonuses are outside the multiplier, so register only the mineral's scaled share there.
    if
        not apply_refinement(identity, "planardamage", attack_bonus and attack_bonus * factor)
        or not apply_refinement(identity, "planardefense", defense_bonus and defense_bonus * factor)
    then
        return false
    end
    local damage = intact and inst.components.weapon ~= nil and inst.components.planardamage or nil
    local forged_defense = M.Enabled(identity.record) or defense_bonus ~= nil
    local defense = forged_defense and inst.components.planardefense or nil
    identity._planar_pending = forged_defense and defense == nil or nil
    return valid(defense)
        and apply_multiplier(identity, "_planar_effect", M.key, defense, factor)
        and apply_multiplier(identity, "_planar_damage_effect", DAMAGE_KEY, damage, factor)
end
return M
