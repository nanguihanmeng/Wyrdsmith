local Rules = require("randomforge/equipment/quality_rules")
local Config = require("randomforge/equipment/lighter_rules")
local Ore = require("randomforge/refinement/slot_rules")
local BossHistory = require("randomforge/history/boss_history")
local Effects = require("randomforge/presentation/lighter_effects")

local M = {}
local projectile_prefab = "rf_lighter_lunar_projectile"
local excluded = { "player", "companion", "wall", "structure" }

local function record(item)
    local identity = item.components.rf_identity
    return identity ~= nil and not identity:IsQuarantined() and identity.record or nil
end

local function alive(inst)
    return inst ~= nil and inst:IsValid() and inst.components.health ~= nil and not inst.components.health:IsDead()
end

local function mode(player)
    if player == nil or player.prefab ~= "willow" then
        return nil
    end
    local updater = player.components.skilltreeupdater
    if updater ~= nil then
        if updater:IsActivated("willow_allegiance_lunar_fire") then
            return "lunar"
        elseif updater:IsActivated("willow_allegiance_shadow_fire") then
            return "shadow"
        end
    end
    return "normal"
end

local function find_burn(target, attacker, item)
    local by_attacker = target ~= nil and target._rf_lighter_burn
    local by_item = by_attacker and by_attacker[attacker]
    local burn = by_item and by_item[item]
    return burn and burn.expires >= GetTime() and burn or nil
end

local function base_damage(data, affinity)
    return Config.modes[affinity].damage * Rules.Multiplier(data.quality, data.strength)
end

function M.GetDamage(item, data, attacker, target, native, special)
    local affinity = item._rf_lighter_impact and "lunar" or mode(attacker)
    local factor = Rules.Multiplier(data.quality, data.strength)
    if affinity == nil then
        return native * factor, special
    end
    local damage = base_damage(data, affinity)
    if affinity ~= "lunar" then
        damage = damage * Ore.DamageMultiplier(Ore.Find(data, "mosaic"))
    end
    local burn = find_burn(target, attacker, item)
    if burn ~= nil then
        damage = damage * (1 + burn.stacks * Config.modes[affinity].vulnerability)
    end

    local _, mineral = Ore.PlanarBonus(Ore.Find(data, "lunar"))
    local planar = ((affinity ~= "normal" and Config.planar or 0) + (mineral or 0))
        * Rules.PlanarMultiplier(data.quality, data.strength)
    if planar > 0 then
        special = special or {}
        special.planar = (special.planar or 0) + planar
    end
    return damage, special
end

local function refresh(item, wearer)
    local data = record(item)
    local weapon = item.components.weapon
    local is_lunar = data ~= nil and mode(wearer) == "lunar"
    item:AddOrRemoveTag("rangedweapon", is_lunar)
    weapon:SetProjectile(is_lunar and projectile_prefab or nil)
    item.projectiledelay = is_lunar and FRAMES or nil
    if is_lunar then
        weapon:SetRange(8, 10)
    else
        weapon:SetRange(data and Config.range[data.quality] or nil)
    end
end

function M.InstallItem(item)
    local equipped = item.components.equippable
    local on_equip, on_unequip = equipped.onequipfn, equipped.onunequipfn
    equipped:SetOnEquip(function(inst, wearer, ...)
        on_equip(inst, wearer, ...)
        refresh(inst, wearer)
    end)
    equipped:SetOnUnequip(function(inst, wearer)
        on_unequip(inst, wearer)
        refresh(inst)
    end)
    item:ListenForEvent("randomforge_dirty", function()
        refresh(item, equipped:IsEquipped() and item.components.inventoryitem.owner or nil)
    end)
end

local function eligible(player, target)
    return alive(target)
        and not target:IsInLimbo()
        and not target:HasAnyTag(unpack(excluded))
        and target.components.combat ~= nil
        and player.components.combat:CanTarget(target)
        and not player.components.combat:IsAlly(target)
end

local function mark(player, target, item, data, affinity)
    if not eligible(player, target) then
        return
    end
    local profile = Config.modes[affinity]
    local now = GetTime()
    local marks = target._rf_lighter_burn or {}
    target._rf_lighter_burn = marks
    local weapons = marks[player] or {}
    marks[player] = weapons
    local burn = weapons[item]
    if burn == nil then
        burn = { stacks = 0 }
        weapons[item] = burn
        burn.task = target:DoPeriodicTask(1, function()
            local health = target.components.health
            if
                not alive(player)
                or health == nil
                or health:IsDead()
                or target:IsInLimbo()
                or GetTime() > burn.expires
            then
                burn.task:Cancel()
                weapons[item] = nil
                if next(weapons) == nil then
                    marks[player] = nil
                end
                return
            end
            local damage = burn.per_stack * burn.stacks * health:GetFireDamageScale()
            if damage > 0 then
                -- Use the native fire resistance and health path without the environmental fire cap or ignition.
                BossHistory.WithHealthSource(
                    target,
                    player,
                    item,
                    health.DoDelta,
                    health,
                    -damage,
                    true,
                    "rf_lighter_burn",
                    nil,
                    player
                )
            end
        end)
    elseif burn.expires < now then
        burn.stacks = 0
    end
    burn.stacks = math.min(Config.max_stacks, burn.stacks + profile.stacks)
    burn.expires = now + profile.duration
    burn.per_stack = profile.burn[data.quality] / Config.max_stacks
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
        if enemy ~= target and eligible(player, enemy) then
            nearby[#nearby + 1] = { enemy = enemy, distance = enemy:GetDistanceSqToPoint(point) }
        end
    end
    table.sort(nearby, function(a, b)
        return a.distance < b.distance or a.distance == b.distance and a.enemy.GUID < b.enemy.GUID
    end)
    local damage = base_damage(data, "lunar") * Config.lunar_splash
    for i = 1, math.min(Config.lunar_targets, #nearby) do
        local enemy = nearby[i].enemy
        Effects.Splash(enemy:GetPosition())
        BossHistory.WithSource(item, enemy.components.combat.GetAttacked, enemy.components.combat, player, damage)
    end
end

local function install_attack(player)
    local combat = player.components.combat
    local original = combat.DoAttack
    combat.DoAttack = function(self, target, item, projectile, ...)
        target = target or self.target
        item = item or self:GetWeapon()
        local data = item ~= nil and item.prefab == "lighter" and record(item) or nil
        local shot = projectile ~= nil and projectile._rf_lighter_shot or nil
        if shot ~= nil and (shot.owner ~= player or shot.item ~= item) then
            return
        end
        local affinity = shot ~= nil and "lunar" or mode(player)
        if data == nil or target == nil or not target:IsValid() or (affinity == "lunar" and shot == nil) then
            return original(self, target, item, projectile, ...)
        end
        local fuel = item.components.fueled
        if fuel == nil or fuel:IsEmpty() then
            return
        end
        local point = target:GetPosition()
        local hit, valid_enemy = false, eligible(player, target)
        local function capture(_, event)
            if
                event.target == target
                and event.weapon == item
                and event.from_doattack
                and event.redirected == nil
                and (event.damageresolved or 0) > 0
            then
                hit = true
            end
        end
        player:ListenForEvent("onhitother", capture)
        local previous_impact = item._rf_lighter_impact
        item._rf_lighter_impact = shot
        local ok, result = pcall(original, self, target, item, projectile, ...)
        item._rf_lighter_impact = previous_impact
        player:RemoveEventCallback("onhitother", capture)
        if not ok then
            error(result, 0)
        end
        if hit then
            Effects.Hit(affinity, point)
            if valid_enemy then
                mark(player, target, item, data, affinity)
                if affinity == "lunar" then
                    splash(player, target, item, data, point)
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
    install_attack(player)
    local function refresh_equipped()
        local item = player.components.inventory:GetEquippedItem(EQUIPSLOTS.HANDS)
        if item ~= nil and item.prefab == "lighter" then
            refresh(item, player)
        end
    end
    player:ListenForEvent("onactivateskill_server", refresh_equipped)
    player:ListenForEvent("ondeactivateskill_server", refresh_equipped)
    player:ListenForEvent("unequip", function(_, data)
        if data.item ~= nil and data.item.prefab == "lighter" then
            player._rf_lighter_guard = nil
        end
    end)
    player:ListenForEvent("death", function()
        player._rf_lighter_guard = nil
    end)
end

local function armed(bernie)
    local leader = bernie.bernieleader
    if not alive(leader) or leader.prefab ~= "willow" then
        return nil
    end
    local item = leader.components.inventory:GetEquippedItem(EQUIPSLOTS.HANDS)
    if item ~= nil and item.prefab == "lighter" and record(item) ~= nil then
        return leader, item
    end
end

function M.InstallBernie(bernie)
    local health, combat = bernie.components.health, bernie.components.combat
    local on_leader_changed = bernie.onLeaderChanged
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
            or not find_burn(event.target, leader, item)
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
