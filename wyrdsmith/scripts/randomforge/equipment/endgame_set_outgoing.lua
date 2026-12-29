local Rules = require("randomforge/equipment/endgame_set_rules")
local Loadout = require("randomforge/equipment/endgame_set_loadout")
local Shield = require("randomforge/equipment/voidcloth_shield")
local Scythe = require("randomforge/equipment/voidcloth_scythe_trait")
local Sword = require("randomforge/equipment/lunarplant_sword_trait")
local Followup = require("randomforge/equipment/lunarplant_followup")
local LunarHat = require("randomforge/equipment/lunarplant_hat_trait")
local M = {}

local function eligible(player, target, weapon, projectile)
    return projectile == nil
        and target ~= nil
        and target ~= player
        and target:IsValid()
        and target.components.health ~= nil
        and not target.components.health:IsDead()
        and target.components.combat ~= nil
        and not target:HasTag("player")
        and not player.components.combat:IsAlly(target)
        and (weapon == nil or not IsRangedWeapon(weapon))
end

function M.Install(player, state)
    local c = player.components
    local combat, health = c.combat, c.health
    local attack, calc = combat.DoAttack, combat.CalcDamage
    local context
    combat.CalcDamage = function(self, target, item, ...)
        if
            context == nil
            or item == nil
            or context.weapon ~= item
            or context.target ~= target
            or context.multiplier == 1
            or item.components.weapon == nil
        then
            return calc(self, target, item, ...)
        end
        local weapon = item.components.weapon
        local original, multiplier = weapon.GetDamage, context.multiplier
        local function scaled(component, ...)
            local ordinary, special = original(component, ...)
            if special ~= nil and special.planar ~= nil then
                local channels = {}
                for name, value in pairs(special) do
                    channels[name] = name == "planar" and value * multiplier or value
                end
                special = channels
            end
            return ordinary ~= nil and ordinary * multiplier or ordinary, special
        end
        weapon.GetDamage = scaled
        local ok, ordinary, special = pcall(calc, self, target, item, ...)
        if weapon.GetDamage == scaled then
            weapon.GetDamage = original
        end
        if not ok then
            error(ordinary, 0)
        end
        return ordinary, special
    end

    combat.DoAttack = function(self, target, weapon, projectile, ...)
        local previous = context
        target, weapon = target or self.target, weapon or self:GetWeapon()
        local gear, now = Loadout.Read(c.inventory), GetTime()
        local is_scythe = weapon ~= nil and weapon == gear.weapon and weapon.prefab == Rules.void.weapon
        local is_sword = weapon ~= nil and weapon == gear.weapon and weapon.prefab == Rules.lunar.weapon
        local armed = (is_scythe or is_sword) and gear.weapon_quality > 2
        local paired_void, paired_lunar = gear.void_pair > 2, gear.lunar_pair > 2
        if
            not eligible(player, target, weapon, projectile)
            or not (armed or paired_void or paired_lunar or gear.lunar_head > 2)
        then
            context = nil
            local ok, result = pcall(attack, self, target, weapon, projectile, ...)
            context = previous
            if not ok then
                error(result, 0)
            end
            return result
        end
        Scythe.Refresh(state.scythe, is_scythe and weapon or nil, gear.weapon_quality, paired_void, now)
        Shield.Refresh(state.shield, c.rf_vitality, gear.void_pair, now)
        Followup.Refresh(state.followup, gear.lunar_pair, now)
        local multiplier = 1
        if is_scythe then
            multiplier = Scythe.Multiplier(
                state.scythe,
                gear.weapon_quality,
                health.currenthealth / math.max(1, c.rf_vitality:GetUnreservedMax())
            )
        elseif is_sword then
            multiplier = Sword.Multiplier(gear.weapon_quality, c.sanity, paired_lunar)
        end
        local hit = false
        local function capture(_, event)
            if
                event.from_doattack
                and event.target == target
                and event.weapon == weapon
                and not event.redirected
                and (event.damageresolved or 0) > 0
            then
                hit = true
            end
        end
        context = { target = target, weapon = weapon, multiplier = multiplier }
        player:ListenForEvent("onhitother", capture)
        local ok, result = pcall(attack, self, target, weapon, projectile, ...)
        player:RemoveEventCallback("onhitother", capture)
        context = previous
        if not ok then
            error(result, 0)
        end
        if hit and player:IsValid() and not health:IsDead() then
            gear = Loadout.Read(c.inventory)
            if is_scythe and gear.weapon == weapon then
                Scythe.OnHit(state.scythe, gear.void_pair > 2, now)
            end
            Shield.OnHit(state.shield, health, c.rf_vitality, gear.void_pair, now)
            LunarHat.OnHit(state.lunar_hat, health, gear.lunar_head, now)
            Followup.Refresh(state.followup, gear.lunar_pair, now)
            Followup.OnHit(state.followup, player, target, weapon, now)
        end
        return result
    end
end

return M
