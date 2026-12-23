local Rules = require("randomforge/equipment/quality_rules")
local ArmorEffect = require("randomforge/equipment/armor_effect")
local Durability = require("randomforge/equipment/durability")
local PlanarEffect = require("randomforge/equipment/planar_effect")
local Traits = require("randomforge/equipment/traits")
local CoverageEffect = require("randomforge/equipment/coverage_effect")
local WreathRules = require("randomforge/equipment/wreath_rules")
local Wreath = require("randomforge/equipment/wraith_wreath")
local Lighter = require("randomforge/equipment/willow_lighter")
local MeteorRefine = require("randomforge/refinement/slot_rules")

local Identity = Class(function(self, inst)
    self.inst = inst
    self.record = nil
    self.quarantine = nil
    self.quarantine_reason = nil
    self._effect = nil
    -- Player inventory records can load without the world's LoadPostPass.
    self._original_onload = inst.OnLoad
    self._onload = function(item, ...)
        if self._original_onload ~= nil then
            self._original_onload(item, ...)
        end
        Durability.FinishLoad(self)
    end
    inst.OnLoad = self._onload
    local repair = inst.components.forgerepairable
    if Rules.repairable_weapons[inst.prefab] and repair ~= nil then
        local original = repair.onrepaired
        local hook = { component = repair, original = original, active = true }
        local function refreshed(...)
            if hook.active and self.inst:IsValid() then
                self:Apply()
                self:Publish()
            end
            return ...
        end
        local wrapper = function(...)
            if original ~= nil then
                return refreshed(original(...))
            end
            return refreshed()
        end
        hook.wrapper = wrapper
        self._repair_hook = hook
        repair:SetOnRepaired(wrapper)
    end
end)

function Identity:IsAssigned()
    return self.record ~= nil
end
function Identity:IsQuarantined()
    return self.quarantine ~= nil
end
function Identity:GetIdentity()
    return Rules.Copy(self.record)
end

function Identity:RemoveEffect()
    CoverageEffect.Remove(self)
    Traits.Remove(self)
    PlanarEffect.Remove(self)
    PlanarEffect.RemoveRefinement(self)
    Durability.Remove(self)
    ArmorEffect.Remove(self)
    if self.inst.prefab == WreathRules.prefab then
        Durability.ForgetComponent(self, Wreath.Remove(self.inst))
    end
    local effect = self._effect
    self._weapon_pending = nil
    if effect == nil then
        return
    end
    effect.record = nil
    local weapon = effect.component or self.inst.components.weapon
    if weapon ~= nil and weapon.GetDamage == effect.wrapper then
        weapon.GetDamage = effect.original
        self._effect = nil
    end
    -- If another source wraps us, leave its call chain in place. Our existing
    -- closure stays neutral and may be re-enabled without adding a second layer.
end

function Identity:Apply()
    if self.record == nil or self.quarantine ~= nil then
        return false
    end
    if self.inst.prefab == WreathRules.prefab and not Wreath.InstallItem(self.inst) then
        return false
    end
    if not PlanarEffect.CanApply(self) then
        return false
    end
    if not Durability.CanApply(self) then
        return false
    end
    if not Traits.CanApply(self) then
        return false
    end
    if not CoverageEffect.CanApply(self) then
        return false
    end
    local planar_factor = Rules.PlanarMultiplier(self.record.quality, self.record.strength)
    if Rules.Adapter(self.inst.prefab) == "fixed_armor" then
        local factor = Rules.Multiplier(self.record.quality, self.record.strength)
        local is_wreath = self.inst.prefab == WreathRules.prefab
        local quality = Rules.qualities[self.record.quality].multiplier
        local wreath_capacity = is_wreath and WreathRules.Capacity(quality, factor / quality) or nil
        return ArmorEffect.Apply(self, factor)
            and Durability.Apply(self, wreath_capacity)
            and PlanarEffect.Apply(self, planar_factor)
            and Traits.Apply(self)
            and CoverageEffect.Apply(self)
            and (
                not is_wreath
                or Wreath.Apply(
                    self.inst,
                    self.record.quality,
                    WreathRules.DamageReduction(self.record.quality, self.record.strength)
                )
            )
    end
    if
        Rules.Adapter(self.inst.prefab) == "hybrid"
        and not ArmorEffect.Apply(self, Rules.Multiplier(self.record.quality, self.record.strength))
    then
        return false
    end
    local weapon = self.inst.components.weapon
    local effect = self._effect
    if effect ~= nil and effect.component ~= weapon then
        effect.record = nil
        if effect.component ~= nil and effect.component.GetDamage == effect.wrapper then
            effect.component.GetDamage = effect.original
        end
        self._effect = nil
        effect = nil
    end
    if
        weapon == nil
        and Rules.repairable_weapons[self.inst.prefab]
        and self.inst.components.forgerepairable ~= nil
        and self.inst:HasTag("broken")
    then
        self._weapon_pending = true
        CoverageEffect.Remove(self)
        return Durability.Apply(self) and PlanarEffect.Apply(self, planar_factor)
    end
    if weapon == nil or type(weapon.GetDamage) ~= "function" then
        return false
    end
    self._weapon_pending = nil
    local factor = Rules.Multiplier(self.record.quality, self.record.strength)
    if effect == nil then
        effect = { component = weapon, original = weapon.GetDamage, factor = factor }
        effect.wrapper = function(component, ...)
            local damage, special = effect.original(component, ...)
            if effect.record == nil or self.inst.components.weapon ~= component or not self.inst:IsValid() then
                return damage, special
            end
            if self.inst.prefab == "lighter" then
                local attacker, target = ...
                return Lighter.GetDamage(self.inst, effect.record, attacker, target, damage, special)
            end
            if self.inst:HasTag("broken") then
                return damage, special
            end
            local factor = effect.factor * MeteorRefine.DamageMultiplier(MeteorRefine.Find(effect.record, "mosaic"))
            if factor == 1 then
                return damage, special
            end
            return damage * factor, special
        end
        self._effect = effect
        weapon.GetDamage = effect.wrapper
    else
        effect.factor = factor
    end
    effect.record = self.record
    return Durability.Apply(self)
        and Traits.Apply(self)
        and CoverageEffect.Apply(self)
        and PlanarEffect.Apply(self, planar_factor)
end

function Identity:Publish()
    local state = self.inst._rf_state_entity
    if state == nil and self.record ~= nil and self.quarantine == nil then
        state = SpawnPrefab("rf_item_state")
        if state ~= nil then
            state:SetOwner(self.inst)
        end
    end
    if state ~= nil and state:IsValid() then
        local assigned = self.record ~= nil and self.quarantine == nil
        state._ruleset:set(assigned and Rules.Ruleset(self.record) or 0)
        state._code:set(assigned and Rules.Encode(self.record.quality, self.record.strength) or 0)
        if state._refine ~= nil then
            state._refine:set(assigned and self.record.meteor_refine or 0)
        end
        if state._refine_slots ~= nil then
            state._refine2:set(assigned and self.record.meteor_refine2 or 0)
            state._refine3:set(assigned and self.record.meteor_refine3 or 0)
            state._refine_slots:set(assigned and (self.record.meteor_slots or 1) or 0)
        end
        self.inst:PushEvent("randomforge_dirty")
    end
    if self.inst.components.rf_history then
        self.inst.components.rf_history:Publish()
    end
end

function Identity:Set(q, s, source)
    if not TheWorld.ismastersim or not self.inst:IsValid() or Rules.Adapter(self.inst.prefab) == nil then
        return false, "server whitelisted equipment only"
    end
    if self:IsQuarantined() then
        return false, "identity quarantined"
    end
    if not Rules.IsValid(q, s) or (source ~= nil and source ~= "crafting") then
        return false, "invalid identity/source"
    end
    local before = self.record
    self.record = Rules.NewRecord(q, s, self.inst.prefab)
    if not self:Apply() then
        self:RemoveEffect()
        self.record = before
        if before ~= nil then
            self:Apply()
        end
        return false, "target component unavailable"
    end
    self:Publish()
    return true
end

function Identity:AssignCrafted(recipe, rng)
    if
        not TheWorld.ismastersim
        or self.record ~= nil
        or self.quarantine ~= nil
        or not Rules.IsCraft(self.inst, recipe)
    then
        return false
    end
    local q, s = Rules.Roll(rng)
    return self:Set(q, s, "crafting")
end

function Identity:OnSave()
    if self.quarantine ~= nil then
        return Rules.Copy(self.quarantine)
    end
    return Durability.Save(self, Rules.Copy(self.record))
end

function Identity:OnLoad(data)
    if data == nil then
        return
    end
    self:RemoveEffect()
    self._durability_loading = nil
    self.record, self.quarantine = nil, nil
    local valid, reason = Rules.ValidateRecord(data, self.inst.prefab)
    if not valid then
        -- Component saves are normally tables; keep arbitrary corrupt payloads
        -- inside a serializable quarantine envelope if they are not tables.
        self.quarantine = type(data) == "table" and Rules.Copy(data) or { schema = "quarantined", payload = data }
        self.quarantine_reason = reason
        self:Publish()
        print("[RandomForge] identity quarantined: " .. reason)
        return
    end
    self.record = Rules.Copy(data)
    self.quarantine_reason = nil
    Durability.BeginLoad(self)
    if not self:Apply() then
        self:RemoveEffect()
        self.quarantine, self.record = self.record, nil
        self.quarantine_reason = "target component unavailable"
    end
    self:Publish()
end

function Identity:LoadPostPass(newents, data)
    Durability.FinishLoad(self)
    if self.record ~= nil and not self:IsQuarantined() then
        self:Apply()
    end
end

function Identity:OnRemoveFromEntity()
    if self.inst.OnLoad == self._onload then
        self.inst.OnLoad = self._original_onload
    end
    self:RemoveEffect()
    local hook = self._repair_hook
    if hook ~= nil then
        hook.active = false
    end
    if hook ~= nil and hook.component.onrepaired == hook.wrapper then
        hook.component:SetOnRepaired(hook.original)
    end
    self._repair_hook = nil
    local state = self.inst._rf_state_entity
    if state ~= nil and state:IsValid() then
        state:Remove()
    end
end

function Identity:GetDebugString()
    if self.quarantine ~= nil then
        return "quarantined: " .. tostring(self.quarantine_reason)
    end
    if self.record == nil then
        return "native (unassigned)"
    end
    return string.format(
        "schema1 q=%d s=%d multiplier=%.6f",
        self.record.quality,
        self.record.strength,
        Rules.Multiplier(self.record.quality, self.record.strength)
    )
end
return Identity
