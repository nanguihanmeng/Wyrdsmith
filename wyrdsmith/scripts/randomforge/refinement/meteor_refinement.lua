local Rules = require("randomforge/equipment/quality_rules")
local RefineRules = require("randomforge/refinement/slot_rules")
local PlanarEffect = require("randomforge/equipment/planar_effect")
local EquipmentEffects = require("randomforge/refinement/ore_effects")
local BossHistory = require("randomforge/history/boss_history")
local LighterState = require("randomforge/equipment/lighter_state")
local DragonflyAggro = require("randomforge/refinement/dragonfly_aggro")
local DragonflyCombo = require("randomforge/refinement/dragonfly_combo")

local M = {}
local SPLASH_EXCLUDE = { "INLIMBO", "player", "structure", "wall", "notarget" }
local SPLASH_REQUIRE = { "_combat", "_health" }

local function Record(item)
    local identity = item ~= nil and item.components.rf_identity or nil
    return identity ~= nil and not identity:IsQuarantined() and identity.record or nil
end

local function Owned(item, inventory)
    local component = item ~= nil and item:IsValid() and item.components.inventoryitem or nil
    if component == nil then
        return false
    end
    if component.owner == inventory.inst then
        return true
    end
    local overflow = inventory:GetOverflowContainer()
    return overflow ~= nil and not overflow.readonlycontainer and component.owner == overflow.inst
end

local function IsMelee(item)
    local weapon = item.components.weapon
    local projectile = item.components.complexprojectile
    return weapon ~= nil and not IsRangedWeapon(item) and (projectile == nil or projectile.ismeleeweapon)
end

function M.CanOpen(player, station)
    local prototyper = station ~= nil and station.components.prototyper or nil
    return player ~= nil
        and player:IsValid()
        and player:HasTag("player")
        and not player:HasTag("playerghost")
        and station ~= nil
        and station.prefab == "researchlab3"
        and station:IsValid()
        and not station:IsInLimbo()
        and prototyper ~= nil
        and prototyper:CanUsePrototyper(player)
        and player:IsNear(station, TUNING.RESEARCH_MACHINE_DIST)
end

local function deliver(inventory, item, position)
    local ok, reason = pcall(inventory.GiveItem, inventory, item, nil, position)
    if item:IsValid() and not item.components.inventoryitem:IsHeld() and item:IsInLimbo() then
        item:ReturnToScene()
        item.Transform:SetPosition(position:Get())
    end
    if not ok then
        print("[RandomForge] refinement inventory delivery: " .. tostring(reason))
    end
end

local function transact(player, operation, rollback)
    player._rf_meteor_refining = true
    local ok, result = pcall(operation)
    if not ok or not result then
        local restored, reason = pcall(rollback)
        if not restored then
            print("[RandomForge] refinement rollback: " .. tostring(reason))
        end
    end
    player._rf_meteor_refining = nil
    if not ok then
        print("[RandomForge] refinement transaction: " .. tostring(result))
    end
    return ok and result == true
end

function M.Hammer(player, station, item, ore, expected, slot)
    if not TheWorld.ismastersim or not M.CanOpen(player, station) or player._rf_meteor_refining then
        return false
    end
    local inventory = player.components.inventory
    if inventory == nil or not Owned(item, inventory) or not Owned(ore, inventory) or item:HasTag("broken") then
        return false
    end
    local record, code = Record(item), RefineRules.ForOre(ore.prefab)
    if record == nil or not Rules.ValidateRecord(record, item.prefab) then
        return false
    end
    local count = record.meteor_slots or 1
    local unlock = RefineRules.CrystalSlot(ore.prefab)
    slot = slot or 1
    local field = RefineRules.slot_fields[slot]
    local profile = RefineRules.Get(code)
    if unlock ~= nil then
        if unlock ~= count + 1 or expected ~= count then
            return false
        end
        field, code = "meteor_slots", unlock
    else
        if
            profile == nil
            or field == nil
            or slot > count
            or (record[field] or 0) ~= expected
            or not RefineRules.CanRefine(Rules.Adapter(item.prefab), expected, code)
        then
            return false
        end
        local present = RefineRules.Find(record, profile.family)
        if present ~= nil and present ~= expected then
            return false
        end
        if
            (profile.planar == "planardamage" and item.components.weapon == nil)
            or ((profile.insulation ~= nil or profile.planar == "planardefense") and item.components.armor == nil)
            or (profile.effect ~= nil and profile.effect.armor_only and item.components.armor == nil)
            or (profile.effect ~= nil and profile.effect.waterproof and not EquipmentEffects.HasWaterproofness(item))
            or (profile.ratio ~= nil or profile.damage_bonus ~= nil)
                and item.prefab ~= "lighter"
                and not IsMelee(item)
        then
            return false
        end
    end

    local unit, changed, publishing
    local position = player:GetPosition()
    local previous = record[field]
    local identity = item.components.rf_identity
    local planar_factor = Rules.PlanarMultiplier(record.quality, record.strength)
    return transact(player, function()
        unit = inventory:RemoveItem(ore, false)
        if
            unit == nil
            or not unit:IsValid()
            or unit.components.inventoryitem:IsHeld()
            or Record(item) ~= record
            or not Owned(item, inventory)
            or not M.CanOpen(player, station)
            or item:HasTag("broken")
            or record[field] ~= previous
        then
            return false
        end
        record[field], changed = code, true
        if not PlanarEffect.Apply(identity, planar_factor) then
            return false
        end
        publishing = true
        identity:Publish()
        unit:Remove()
        return true
    end, function()
        if changed then
            record[field] = previous
            local restored, applied = pcall(PlanarEffect.Apply, identity, planar_factor)
            if not restored or not applied then
                print("[RandomForge] refinement effects could not be restored: " .. tostring(applied))
            elseif publishing then
                local published, reason = pcall(identity.Publish, identity)
                if not published then
                    print("[RandomForge] refinement rollback publication: " .. tostring(reason))
                end
            end
        end
        if unit ~= nil and unit:IsValid() and not unit.components.inventoryitem:IsHeld() then
            deliver(inventory, unit, position)
        end
    end)
end

function M.CraftCrystal(player, station, slot)
    local recipe = RefineRules.recipes[slot]
    if not TheWorld.ismastersim or recipe == nil or not M.CanOpen(player, station) or player._rf_meteor_refining then
        return false
    end
    local inventory = player.components.inventory
    if inventory == nil then
        return false
    end
    local needed = { recipe[1], recipe[2] }
    local plan = {}
    local function collect(items)
        for _, item in pairs(items) do
            local profile = RefineRules.Get(RefineRules.ForOre(item.prefab))
            local tier = profile ~= nil and profile.quality or nil
            if tier ~= nil and needed[tier] ~= nil and needed[tier] > 0 and not item:HasTag("nocrafting") then
                local stack = item.components.stackable
                local count = math.min(needed[tier], stack ~= nil and stack:StackSize() or 1)
                plan[#plan + 1] = { item, count }
                needed[tier] = needed[tier] - count
            end
        end
    end
    collect(inventory.itemslots)
    local overflow = inventory:GetOverflowContainer()
    if overflow ~= nil and not overflow.excludefromcrafting and not overflow.readonlycontainer then
        collect(overflow.slots)
    end
    if needed[1] > 0 or needed[2] > 0 then
        return false
    end
    local reserved, product = {}
    local position = player:GetPosition()
    return transact(player, function()
        product = SpawnPrefab(recipe[3])
        if product == nil then
            return false
        end
        product.Transform:SetPosition(position:Get())
        for _, row in ipairs(plan) do
            local ore = row[1]
            for _ = 1, row[2] do
                if
                    not ore:IsValid()
                    or ore.components.inventoryitem:GetGrandOwner() ~= player
                    or not M.CanOpen(player, station)
                then
                    return false
                end
                local unit = inventory:RemoveItem(ore, false)
                if unit == nil or not unit:IsValid() or unit.components.inventoryitem:IsHeld() then
                    return false
                end
                reserved[#reserved + 1] = unit
            end
        end
        if not M.CanOpen(player, station) then
            return false
        end
        deliver(inventory, product, position)
        for _, item in ipairs(reserved) do
            item:Remove()
        end
        return true
    end, function()
        if product ~= nil then
            product:Remove()
        end
        for _, item in ipairs(reserved) do
            deliver(inventory, item, position)
        end
    end)
end

local function Splash(player, center, x, y, z, damage, profile)
    local combat = player:IsValid() and player.components.combat or nil
    if combat == nil then
        return
    end
    local nearby = TheSim:FindEntities(x, y, z, RefineRules.Radius, SPLASH_REQUIRE, SPLASH_EXCLUDE)
    local targets = {}
    for _, target in ipairs(nearby) do
        local other = target.components.combat
        if
            target ~= center
            and target ~= player
            and other ~= nil
            and (target:HasTag("hostile") or other.target == player)
            and combat:CanTarget(target)
            and not combat:IsAlly(target)
        then
            targets[#targets + 1] = target
        end
    end
    table.sort(targets, function(a, b)
        local da = a:GetDistanceSqToPoint(x, y, z)
        local db = b:GetDistanceSqToPoint(x, y, z)
        return da == db and a.GUID < b.GUID or da < db
    end)
    local count = 0
    for _, target in ipairs(targets) do
        if not player:IsValid() or player.components.combat ~= combat then
            break
        end
        if
            target:IsValid()
            and target.components.combat ~= nil
            and combat:CanTarget(target)
            and not combat:IsAlly(target)
        then
            local spark = SpawnPrefab("rf_meteor_embers_fx")
            if spark ~= nil then
                local tx, ty, tz = target.Transform:GetWorldPosition()
                spark.Transform:SetPosition(tx, ty + 0.45, tz)
            end
            target.components.combat:GetAttacked(player, damage * profile.ratio, nil, nil)
            count = count + 1
            if count == profile.targets then
                break
            end
        end
    end
end

local function InstallWeaponProc(player)
    local combat = player.components.combat
    if combat == nil then
        return
    end
    local original = combat.DoAttack
    local state = {}
    combat.DoAttack = function(self, target, weapon, projectile, ...)
        target = target or self.target
        weapon = weapon or self:GetWeapon()
        local record = Record(weapon)
        local _, profile = RefineRules.Find(record, "dragonfly")
        if
            projectile ~= nil
            or profile == nil
            or profile.ratio == nil
            or target == nil
            or not target:IsValid()
            or player.components.inventory:GetEquippedItem(EQUIPSLOTS.HANDS) ~= weapon
            or not IsMelee(weapon)
            or (weapon.prefab == "lighter" and (player.prefab ~= "willow" or weapon:HasTag("fueldepleted")))
        then
            state.combo = nil
            return original(self, target, weapon, projectile, ...)
        end

        -- The opening attack itself may cause the target to acquire aggro.
        local now = GetTime()
        local can_open = DragonflyAggro.IsQuiet(player, now, RefineRules.Window)
        local damage, x, y, z, triggered
        local killed = false
        local function CaptureKill(_, data)
            if data ~= nil and data.victim == target and data.from_doattack then
                killed = true
            end
        end
        local function Capture(_, data)
            -- Minion death can emit an attacked event without combat data.
            if
                damage == nil
                and data ~= nil
                and data.attacker == player
                and data.weapon == weapon
                and data.from_doattack
                and data.redirected == nil
                and (data.damageresolved or 0) > 0
                and (data.original_damage or 0) > 0
            then
                damage = data.original_damage
                x, y, z = target.Transform:GetWorldPosition()
                -- Record the hit before native durability loss can unequip the weapon.
                triggered =
                    DragonflyCombo.OnHit(state, weapon, target, LighterState.CombatEpoch(weapon), now, can_open, killed)
            end
        end
        player:ListenForEvent("attacked", Capture, target)
        player:ListenForEvent("killed", CaptureKill)
        local ok, result = pcall(original, self, target, weapon, projectile, ...)
        player:RemoveEventCallback("attacked", Capture, target)
        player:RemoveEventCallback("killed", CaptureKill)
        if not ok then
            error(result, 0)
        end
        if triggered then
            BossHistory.WithSource(weapon, Splash, player, target, x, y, z, damage, profile)
        end
        return result
    end
    player:ListenForEvent("unequip", function(_, data)
        if state.combo ~= nil and data ~= nil and data.item == state.combo.weapon then
            state.combo = nil
        end
    end)
    player:ListenForEvent("death", function()
        state.combo, state.kill_ready = nil, nil
    end)
end

function M.InstallPlayer(player)
    if player.components.inventory == nil then
        return
    end
    EquipmentEffects.InstallPlayer(player)
    DragonflyAggro.InstallPlayer(player)
    InstallWeaponProc(player)
    local temperature = player.components.temperature
    if temperature ~= nil then
        local get_insulation = temperature.GetInsulation
        temperature.GetInsulation = function(self, ...)
            local winter, summer = get_insulation(self, ...)
            local profile = EquipmentEffects.Best(player, "oasis")
            return winter, summer + (profile ~= nil and profile.insulation or 0)
        end
    end
    local health = player.components.health
    if health ~= nil then
        local get_scale = health.GetFireDamageScale
        health.GetFireDamageScale = function(self, ...)
            local scale = get_scale(self, ...)
            local profile = EquipmentEffects.Best(player, "oasis")
            return scale * (profile ~= nil and profile.fire_scale or 1)
        end
    end
end

M.InstallHealer = EquipmentEffects.InstallHealer
M.InstallCombat = DragonflyAggro.InstallCombat

return M
