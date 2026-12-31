local Rules = require("randomforge/equipment/quality_rules")
local Config = require("randomforge/equipment/lighter_rules")
local Ore = require("randomforge/refinement/slot_rules")
local BossHistory = require("randomforge/history/boss_history")
local Effects = require("randomforge/presentation/lighter_effects")
local State = require("randomforge/equipment/lighter_state")
local Burn = require("randomforge/equipment/lighter_burn")
local Ignition = require("randomforge/equipment/lighter_ignition")

local M = {}
local projectile_prefab = "rf_lighter_lunar_projectile"
local function base_damage(data, affinity)
    return Config.modes[affinity].damage * Rules.Multiplier(data.quality, data.strength)
end

function M.GetDamage(item, data, attacker, target, native, special)
    if State.IsEmpty(item) then
        return Config.empty_damage
    end
    if item:HasTag("broken") then
        return native, special
    end
    local affinity = item._rf_lighter_impact and "lunar" or State.Mode(attacker)
    local factor = Rules.Multiplier(data.quality, data.strength)
    if affinity == nil then
        return native * factor, special
    end
    local damage = base_damage(data, affinity)
    if affinity ~= "lunar" then
        damage = damage * Ore.DamageMultiplier(Ore.Find(data, "mosaic"))
    end
    local burn = Burn.GetMark(target, attacker, item)
    if burn ~= nil then
        damage = damage * (1 + burn.stacks * Config.modes[affinity].vulnerability)
    end

    local _, mineral = Ore.PlanarBonus(Ore.Find(data, "lunar"))
    local planar = ((affinity ~= "normal" and Config.planar or 0) + (mineral or 0))
        * Rules.PlanarMultiplier(data.quality, data.strength)
    if planar > 0 then
        local damage_by_type = {}
        if type(special) == "table" then
            for kind, amount in pairs(special) do
                damage_by_type[kind] = amount
            end
        end
        damage_by_type.planar = (damage_by_type.planar or 0) + planar
        special = damage_by_type
    end
    return damage, special
end

local function refresh(item, wearer)
    local data = not State.IsEmpty(item) and State.Record(item) or nil
    local weapon = item.components.weapon
    local affinity = data ~= nil and State.Mode(wearer) or nil
    local is_lunar = affinity == "lunar"
    Effects.SetHeldFlame(item, wearer, affinity)
    item:AddOrRemoveTag("rangedweapon", is_lunar)
    weapon:SetProjectile(is_lunar and projectile_prefab or nil)
    item.projectiledelay = is_lunar and FRAMES or nil
    if is_lunar then
        weapon:SetRange(Config.lunar_attack_range, Config.lunar_hit_range)
    else
        weapon:SetRange(data and Config.range[data.quality] or nil)
    end
end

function M.InstallItem(item)
    if item._rf_lighter_combat_installed then
        return
    end
    item._rf_lighter_combat_installed = true
    local weapon = item.components.weapon
    local native_attack = weapon.onattack
    if native_attack ~= nil then
        weapon:SetOnAttack(function(inst, attacker, target, ...)
            if target ~= nil and target == inst._rf_lighter_elemental_target then
                return Ignition.ProtectAttack(native_attack, inst, attacker, target, ...)
            end
            return native_attack(inst, attacker, target, ...)
        end)
    end
    local last_owner
    item:ListenForEvent("onputininventory", function(inst, owner)
        if owner ~= last_owner then
            last_owner = owner
            State.InvalidateCombat(inst)
        end
    end)
    item:ListenForEvent("ondropped", State.InvalidateCombat)
    item:ListenForEvent("equipped", function(_, data)
        refresh(item, data.owner)
    end)
    item:ListenForEvent("unequipped", function()
        refresh(item)
    end)
    item:ListenForEvent("randomforge_dirty", function()
        refresh(item, State.GetWearer(item))
    end)
end

local function splash(player, target, item, data, point)
    local targets = TheSim:FindEntities(
        point.x,
        point.y,
        point.z,
        Config.lunar_radius,
        { "_combat", "_health" },
        { "INLIMBO", "player", "companion", "wall", "structure" }
    )
    local nearby = {}
    for _, enemy in ipairs(targets) do
        if enemy ~= target and Burn.CanMark(player, enemy) then
            nearby[#nearby + 1] = { enemy = enemy, distance = enemy:GetDistanceSqToPoint(point) }
        end
    end
    table.sort(nearby, function(a, b)
        return a.distance < b.distance or a.distance == b.distance and a.enemy.GUID < b.enemy.GUID
    end)
    local damage = base_damage(data, "lunar") * Config.lunar_splash
    local hits = 0
    for _, entry in ipairs(nearby) do
        if not player:IsValid() or player.components.combat == nil then
            break
        end
        local enemy = entry.enemy
        -- An earlier splash can kill or remove another queued target.
        if Burn.CanMark(player, enemy) then
            local combat = enemy.components.combat
            Effects.Splash(enemy:GetPosition())
            BossHistory.WithSource(item, combat.GetAttacked, combat, player, damage)
            hits = hits + 1
            if hits == Config.lunar_targets then
                break
            end
        end
    end
end

local function install_attack(player)
    local combat = player.components.combat
    local original = combat.DoAttack
    combat.DoAttack = function(self, target, item, projectile, ...)
        target = target or self.target
        item = item or self:GetWeapon()
        local data = item ~= nil and item.prefab == "lighter" and not State.IsEmpty(item) and State.Record(item) or nil
        local shot = projectile ~= nil and projectile._rf_lighter_shot or nil
        if shot ~= nil and (shot.owner ~= player or shot.item ~= item) then
            return
        end
        local affinity = shot ~= nil and "lunar" or State.Mode(player)
        -- The initial Lunar attack delegates to the native launcher. Only the
        -- validated projectile hit re-enters DoAttack with our shot attached.
        if data == nil or target == nil or not target:IsValid() or (affinity == "lunar" and shot == nil) then
            return original(self, target, item, projectile, ...)
        end
        local fuel = item.components.fueled
        if fuel == nil or fuel:IsEmpty() then
            return
        end
        -- Snapshot the contact before damage can move or remove the target.
        local target_point = target:GetPosition()
        local point, rotation
        if shot ~= nil then
            point = projectile:GetPosition()
            point.y = math.max(point.y, target_point.y + 0.65)
            rotation = projectile.Transform:GetRotation()
        else
            -- Native DoAttack ends with stimuli, instancemult,
            -- instrangeoverride, instpos. Only instpos anchors this effect.
            local attack_origin = select(4, ...) or self.temppos
            point, rotation = Effects.Contact(player, target, attack_origin)
        end
        local hit, valid_enemy = false, Burn.CanMark(player, target)
        local function capture(_, event)
            if
                event.target == target
                and event.weapon == item
                and event.from_doattack
                and event.redirected == nil
                and (event.damageresolved or 0) > 0
            then
                hit = true
                if valid_enemy and (affinity == "lunar" or affinity == "shadow") then
                    item._rf_lighter_elemental_target = target
                end
            end
        end
        player:ListenForEvent("onhitother", capture)
        local previous_impact = item._rf_lighter_impact
        local previous_elemental_target = item._rf_lighter_elemental_target
        item._rf_lighter_impact = shot
        item._rf_lighter_elemental_target = nil
        local ok, result = pcall(original, self, target, item, projectile, ...)
        item._rf_lighter_impact = previous_impact
        item._rf_lighter_elemental_target = previous_elemental_target
        player:RemoveEventCallback("onhitother", capture)
        if not ok then
            error(result, 0)
        end
        if hit then
            local full_burn = valid_enemy and Burn.Apply(player, target, item, data, affinity)
            Effects.Hit(affinity, point, rotation, affinity == "shadow" and full_burn)
            if valid_enemy then
                if affinity == "lunar" then
                    splash(player, target, item, data, target_point)
                end
            end
            if item:IsValid() then
                fuel:DoDelta(-Config.modes[affinity].fuel, player)
            end
        end
        return result
    end
end

function M.InstallPlayer(player)
    local combat = player.components.combat
    if combat == nil or type(combat.DoAttack) ~= "function" or combat._rf_lighter_installed then
        return
    end
    combat._rf_lighter_installed = true
    install_attack(player)
    local function refresh_equipped()
        local item = player.components.inventory:GetEquippedItem(EQUIPSLOTS.HANDS)
        if item ~= nil and item.prefab == "lighter" then
            refresh(item, player)
        end
    end
    player:ListenForEvent("onactivateskill_server", refresh_equipped)
    player:ListenForEvent("ondeactivateskill_server", refresh_equipped)
end

return M
