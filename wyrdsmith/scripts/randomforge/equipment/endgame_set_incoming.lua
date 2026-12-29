local Loadout = require("randomforge/equipment/endgame_set_loadout")
local LunarArmor = require("randomforge/equipment/lunarplant_armor_trait")
local LunarHat = require("randomforge/equipment/lunarplant_hat_trait")
local VoidArmor = require("randomforge/equipment/voidcloth_armor_trait")
local VoidHat = require("randomforge/equipment/voidcloth_hat_trait")
local Shield = require("randomforge/equipment/voidcloth_shield")
local Scythe = require("randomforge/equipment/voidcloth_scythe_trait")
local WandaAge = require("randomforge/equipment/wanda_endgame_age")
local M = {}

local function is_enemy(player, attacker)
    return attacker ~= nil
        and attacker ~= player
        and attacker:IsValid()
        and not attacker:HasTag("player")
        and not player.components.combat:IsAlly(attacker)
end

function M.Install(player, state)
    local combat, health = player.components.combat, player.components.health
    local vitality = player.components.rf_vitality
    local attacked, delta, modifier = combat.GetAttacked_Internal, health.DoDelta, health.deltamodifierfn
    local current_hit, active_delta

    local function reduce_damage(damage)
        local gear, now = Loadout.Read(player.components.inventory), GetTime()
        local maximum = vitality:GetUnreservedMax()
        Shield.Refresh(state.shield, vitality, gear.void_pair, now, true)
        damage = LunarArmor.Reduce(state.lunar_armor, damage, maximum, gear.lunar_body, now)
        damage = VoidArmor.Reduce(state.void_armor, damage, maximum, gear.void_body, now)
        local remaining = Shield.Absorb(state.shield, player, vitality, damage, now, true)
        state.shield_blocked_hit = damage > 0 and remaining == 0
        return remaining
    end

    local function on_health_loss(amount, hit, continued)
        if health:IsDead() then
            return
        end
        local gear = Loadout.Read(player.components.inventory)
        local now = GetTime()
        if gear.lunar_head > 2 then
            LunarHat.OnDamage(state.lunar_hat, amount, now, hit, continued)
        end
        if not continued then
            Scythe.Clear(state.scythe)
            VoidHat.OnDamage(state.void_hat, gear.void_head, now)
        end
    end

    local aging
    if player.prefab == "wanda" then
        aging, state.lunar_hat.can_recover = WandaAge.Install(player, vitality, function(afflicter)
            return active_delta ~= nil and active_delta.attacker == afflicter
        end, reduce_damage, on_health_loss)
    end

    VoidHat.Listen(player, state.void_hat, is_enemy)
    combat.GetAttacked_Internal = function(self, attacker, ...)
        local previous, previous_block = current_hit, state.shield_blocked_hit
        current_hit = is_enemy(player, attacker) and { attacker = attacker } or nil
        state.shield_blocked_hit = nil
        local ok, result = pcall(attacked, self, attacker, ...)
        current_hit, state.shield_blocked_hit = previous, previous_block
        if not ok then
            error(result, 0)
        end
        return result
    end
    health.DoDelta = function(self, amount, overtime, cause, ignore_invincible, afflicter, ...)
        local previous = active_delta
        local hit = current_hit
        -- Native fire damage also supplies an afflicter. Require the direct
        -- Combat hit before recording loss or spending shield.
        local is_direct_hit = amount < 0 and not overtime and hit ~= nil and hit.attacker == afflicter and not hit.used
        active_delta = is_direct_hit and hit or nil
        if is_direct_hit then
            hit.used = true
        end
        local before = self.currenthealth
        local ok, result = pcall(delta, self, amount, overtime, cause, ignore_invincible, afflicter, ...)
        active_delta = previous
        if not ok then
            error(result, 0)
        end
        if not aging and is_direct_hit and self.currenthealth < before then
            on_health_loss(before - self.currenthealth)
        end
        return result
    end
    health.deltamodifierfn = function(inst, amount, ...)
        if modifier ~= nil then
            amount = modifier(inst, amount, ...)
        end
        if amount >= 0 or active_delta == nil or aging then
            return amount
        end
        -- The native per-hit cap runs later. Clamp before purchasing protection
        -- so the shield never pays for damage the engine would already discard.
        local damage = -amount
        if health.maxdamagetakenperhit ~= nil and not health._ignore_maxdamagetakenperhit then
            damage = math.min(damage, -health.maxdamagetakenperhit)
        end
        return -reduce_damage(damage)
    end
end

return M
