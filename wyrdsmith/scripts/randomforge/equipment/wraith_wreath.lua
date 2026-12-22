local Rules = require("randomforge/equipment/wreath_rules")
local Shield = require("randomforge/equipment/wreath_shield")
local LunarMark = require("randomforge/equipment/wreath_lunar_mark")
local InstallAura = require("randomforge/presentation/wreath_aura")
local Durability = require("randomforge/equipment/durability")
local M = {}
local WREATH_SOURCE = "wyrdsmith_wreath"

local function is_valid(inst)
    return inst ~= nil and (inst.IsValid == nil or inst:IsValid())
end

local function worn_bonuses(player)
    if player == nil or player.prefab ~= "wendy" or not player:IsValid() or player:HasTag("playerghost") then
        return nil
    end
    local inventory = player.components.inventory
    local item = inventory and inventory:GetEquippedItem(EQUIPSLOTS.HEAD)
    if item ~= nil and item:IsValid() then
        return item._rf_wreath_bonuses, item._rf_wreath_damage_reduction
    end
end

local function abigail_bonuses(ghost)
    local owner = ghost._playerlink
    local bond = owner and owner.components.ghostlybond
    if bond ~= nil and bond.ghost == ghost and bond.summoned then
        return worn_bonuses(owner)
    end
end

local function bonus_health(ghost)
    local bonuses = abigail_bonuses(ghost)
    return bonuses ~= nil and ghost.base_max_health * bonuses.health or 0
end

local function refresh_abigail(ghost, restored_health)
    local health = ghost.components.health
    local bonuses, reduction = abigail_bonuses(ghost)
    local lunar = ghost:HasTag("lunar_aligned")
    local shadow = ghost:HasTag("shadow_aligned")
    local defense = ghost.components.planardefense
    if lunar and bonuses ~= nil and bonuses.lunar_defense > 0 then
        defense:AddBonus(ghost, bonuses.lunar_defense, WREATH_SOURCE)
    else
        defense:RemoveBonus(ghost, WREATH_SOURCE)
    end
    local damage = ghost.components.planardamage
    if lunar and bonuses ~= nil and bonuses.lunar_damage > 0 then
        damage:AddBonus(ghost, bonuses.lunar_damage, WREATH_SOURCE)
    else
        damage:RemoveBonus(ghost, WREATH_SOURCE)
    end
    if shadow and reduction ~= nil and reduction > 0 then
        health.externalabsorbmodifiers:SetModifier(ghost, reduction, WREATH_SOURCE)
    else
        health.externalabsorbmodifiers:RemoveModifier(ghost, WREATH_SOURCE)
    end
    local maximum = ghost.base_max_health + ghost.bonus_max_health + bonus_health(ghost)
    if maximum ~= health.maxhealth or restored_health ~= nil then
        local current = restored_health or health.currenthealth
        health.maxhealth = maximum
        if not health:IsDead() then
            if restored_health ~= nil or current > maximum then
                health:SetVal(math.min(current, maximum))
            end
            health:DoDelta(0, true, nil, true, nil, true)
        end
        local owner = ghost._playerlink
        local bar = owner and owner.components.pethealthbar
        if bar ~= nil then
            bar:SetMaxHealth(health.maxhealth)
        end
    end
end

local function refresh_owner(player)
    local bond = player and player.components.ghostlybond
    local ghost = bond and bond.ghost
    if ghost ~= nil and ghost:IsValid() and ghost._playerlink == player then
        refresh_abigail(ghost)
    end
end

local function add_weather_component(inst, name)
    if inst.components[name] ~= nil then
        return
    end
    local component = inst:AddComponent(name)
    inst._rf_wreath_weather = inst._rf_wreath_weather or {}
    inst._rf_wreath_weather[name] = component
    return component
end

local function pair_is_mounted(inst, installed)
    return is_valid(inst)
        and inst.components.armor == installed.armor
        and Durability.SharedPerishable(inst) == installed.perish
end

function M.InstallItem(inst)
    if inst._rf_wreath_installed ~= nil then
        return pair_is_mounted(inst, inst._rf_wreath_installed)
    end
    local perish = inst.components.perishable
    local equippable = inst.components.equippable
    if perish == nil or inst.components.armor ~= nil or equippable == nil then
        return false
    end
    local base_perish_time = perish.perishtime
    local armor = inst:AddComponent("armor")
    armor:InitCondition(Rules.wear_capacity, Rules.absorption)
    armor.condition = armor.maxcondition * math.max(0, math.min(1, perish:GetPercent()))
    local installed = {
        armor = armor,
        perish = perish,
        perish_time = base_perish_time,
        equippable = equippable,
        inventoryitem = inst.components.inventoryitem,
    }
    inst._rf_wreath_installed = installed
    Durability.SetSharedPerishArmor(inst, armor)
    perish:SetNewMaxPerishTime(TUNING.TOTAL_DAY_TIME * Rules.perish_days)
    if not inst:HasTag("hide_percentage") then
        inst:AddTag("hide_percentage")
        installed.hide_percentage = true
    end
    inst._rf_wreath_sanity = inst.components.equippable.dapperness

    -- Perishable owns both the saved fraction and the inventory meter.
    armor.OnSave = function() end
    armor.GetPercent = function(self)
        return pair_is_mounted(inst, installed) and math.max(0, perish:GetPercent())
            or self.condition / self.maxcondition
    end
    armor.SetCondition = function(self, amount)
        if not pair_is_mounted(inst, installed) then
            return
        end
        self.condition = math.clamp(amount, 0, self.maxcondition)
        perish:SetPercent(self.condition / self.maxcondition)
        if self.condition <= 0 and pair_is_mounted(inst, installed) then
            local inventoryitem = inst.components.inventoryitem
            local owner = inventoryitem ~= nil and inventoryitem.owner or nil
            if owner ~= nil then
                owner:PushEvent("armorbroke", { armor = inst })
            end
            if pair_is_mounted(inst, installed) then
                perish:Perish()
            end
        end
    end
    local get_absorption = armor.GetAbsorption
    armor.GetAbsorption = function(self, ...)
        if inst._rf_wreath_bonuses ~= nil and pair_is_mounted(inst, installed) then
            return get_absorption(self, ...)
        end
    end
    local take_damage = armor.TakeDamage
    local last_hit
    armor.TakeDamage = function(self, wear, ...)
        if not pair_is_mounted(inst, installed) then
            return
        end
        local hit = installed.hit
        local shield = installed.shield
        local sanity_wear
        -- Native inventory applies wear once per armor. Its callbacks can apply other wear.
        installed.hit = nil
        if hit ~= nil and wear > 0 and self.condition > 0 then
            -- TakeDamage still applies its native loss multipliers.
            local multiplier = self.conditionlossmultipliers:Get()
            if multiplier > 0 then
                local now = GetTime()
                sanity_wear = wear * multiplier
                local shield_wear = shield ~= nil and shield.wear_multiplier(hit.attacker)
                if shield_wear then
                    wear = wear * shield_wear
                elseif last_hit ~= nil and now >= last_hit and now - last_hit <= Rules.followup_window then
                    wear = wear * Rules.followup_wear
                end
                wear = math.min(wear, self.maxcondition * Rules.max_wear_fraction / multiplier)
                last_hit = now
            end
        end
        if shield ~= nil then
            return shield.take_damage(sanity_wear, take_damage, self, wear, ...)
        end
        return take_damage(self, wear, ...)
    end
    local function on_perish(_, data)
        if pair_is_mounted(inst, installed) then
            armor.condition = armor.maxcondition * math.max(0, data.percent)
        end
    end
    installed.on_perish = on_perish
    inst:ListenForEvent("perishchange", on_perish)
    return true
end

function M.Apply(inst, quality, damage_reduction)
    if not is_valid(inst) or inst.components == nil then
        return false
    end
    local installed = inst._rf_wreath_installed
    if
        installed == nil
        or not pair_is_mounted(inst, installed)
        or inst.components.equippable ~= installed.equippable
    then
        return false
    end
    local bonuses = Rules.bonuses[quality]
    if installed.shield == nil then
        installed.shield = Shield.Install(inst)
        installed.aura = InstallAura(inst)
    else
        installed.shield.refresh()
        installed.aura.refresh()
    end
    inst._rf_wreath_bonuses = bonuses
    inst._rf_wreath_damage_reduction = damage_reduction
    inst.components.equippable.dapperness = inst._rf_wreath_sanity * (1 + bonuses.sanity)
    local waterproofer = add_weather_component(inst, "waterproofer")
    if waterproofer ~= nil then
        waterproofer:SetEffectiveness(Rules.waterproofness)
    end
    local insulator = add_weather_component(inst, "insulator")
    if insulator ~= nil then
        insulator:SetSummer()
        insulator:SetInsulation(Rules.summer_insulation)
    end
    local inventoryitem = inst.components.inventoryitem
    if inventoryitem == installed.inventoryitem and inventoryitem ~= nil then
        refresh_owner(inventoryitem.owner)
    end
    return true
end

function M.Remove(inst)
    if not is_valid(inst) then
        return
    end
    local installed = inst._rf_wreath_installed
    if installed == nil then
        return
    end
    if installed.shield ~= nil and installed.shield.remove ~= nil then
        installed.shield.remove()
    end
    if installed.aura ~= nil and installed.aura.remove ~= nil then
        installed.aura.remove()
    end
    inst._rf_wreath_bonuses = nil
    inst._rf_wreath_damage_reduction = nil
    if inst.components.equippable == installed.equippable then
        inst.components.equippable.dapperness = inst._rf_wreath_sanity
    end
    if inst._rf_wreath_weather ~= nil then
        for name, component in pairs(inst._rf_wreath_weather) do
            if inst.components[name] == component then
                inst:RemoveComponent(name)
            end
        end
        inst._rf_wreath_weather = nil
    end
    if inst.components.inventoryitem == installed.inventoryitem and installed.inventoryitem ~= nil then
        refresh_owner(installed.inventoryitem.owner)
    end
    if inst.RemoveEventCallback ~= nil then
        inst:RemoveEventCallback("perishchange", installed.on_perish)
    end
    Durability.ClearSharedPerishArmor(inst, installed.armor)
    if inst.components.armor == installed.armor then
        inst:RemoveComponent("armor")
    end
    if inst.components.perishable == installed.perish then
        installed.perish:SetNewMaxPerishTime(installed.perish_time)
    end
    if installed.hide_percentage then
        inst:RemoveTag("hide_percentage")
    end
    inst._rf_wreath_installed = nil
    inst._rf_wreath_sanity = nil
    return installed.armor
end

local function install_combat_wear(inventory)
    local apply_damage = inventory.ApplyDamage
    inventory.ApplyDamage = function(self, ...)
        local crown = self:GetEquippedItem(EQUIPSLOTS.HEAD)
        local installed = crown ~= nil and crown._rf_wreath_bonuses ~= nil and crown._rf_wreath_installed
        if not installed or not pair_is_mounted(crown, installed) then
            return apply_damage(self, ...)
        end

        -- Combat's inventory call supplies the context that Armor:TakeDamage lacks.
        local previous = installed.hit
        local _, attacker = ...
        installed.hit = { attacker = attacker }
        local ok, remaining, special = pcall(apply_damage, self, ...)
        installed.hit = previous
        if not ok then
            error(remaining, 0)
        end
        return remaining, special
    end
end

function M.InstallPlayer(player)
    local inventory = player.components.inventory
    if inventory ~= nil then
        install_combat_wear(inventory)
    end
    if player.prefab ~= "wendy" then
        return
    end
    local function update_head(owner, data)
        if data ~= nil and data.eslot == EQUIPSLOTS.HEAD then
            refresh_owner(owner)
        end
    end
    player:ListenForEvent("equip", update_head)
    player:ListenForEvent("unequip", update_head)
    player:ListenForEvent("ghostlybond_summoncomplete", refresh_owner)
    player:ListenForEvent("ghostlybond_recallcomplete", refresh_owner)
    player:ListenForEvent("ms_becameghost", refresh_owner)
    player:ListenForEvent("ms_respawnedfromghost", refresh_owner)
end

function M.InstallAbigail(ghost)
    ghost:ListenForEvent("onhitother", function(_, data)
        local bonuses = abigail_bonuses(ghost)
        if bonuses ~= nil and ghost:HasTag("lunar_aligned") then
            LunarMark.Apply(data, bonuses)
        end
    end)
    local health = ghost.components.health
    local set_max_health = health.SetMaxHealth
    health.SetMaxHealth = function(self, maximum)
        return set_max_health(self, maximum + bonus_health(ghost))
    end
    local set_val = health.SetVal
    local function pack(...)
        return { n = select("#", ...), ... }
    end
    health.SetVal = function(self, value, ...)
        local depth = ghost._rf_wreath_setval_depth or 0
        local extra = bonus_health(ghost)
        if extra == 0 or depth > 0 then
            return set_val(self, value, ...)
        end

        ghost._rf_wreath_setval_depth = 1
        local result = pack(pcall(set_val, self, value, ...))
        ghost._rf_wreath_setval_depth = nil
        if not result[1] then
            error(result[2], 0)
        end
        if is_valid(ghost) and ghost.components.health == self and not self:IsDead() then
            local native_maximum = ghost.base_max_health + ghost.bonus_max_health
            if self.maxhealth == native_maximum then
                local extra = bonus_health(ghost)
                if extra > 0 then
                    self.maxhealth = native_maximum + extra
                end
            end
        end
        return unpack(result, 2, result.n)
    end

    local save_health, load_health = health.OnSave, health.OnLoad
    health.OnSave = function(self)
        local data = save_health(self)
        data.rf_wreath_health = bonus_health(ghost) > 0 or nil
        return data
    end
    health.OnLoad = function(self, data)
        if data ~= nil and data.rf_wreath_health then
            ghost._rf_wreath_loaded_health = data.health
        end
        return load_health(self, data)
    end
    local link_to_player = ghost.LinkToPlayer
    local lost_player = ghost._onlostplayerlink
    ghost._onlostplayerlink = function(...)
        lost_player(...)
        if ghost:IsValid() then
            refresh_abigail(ghost)
        end
    end
    ghost.LinkToPlayer = function(self, player)
        link_to_player(self, player)
        self:DoTaskInTime(0, function()
            if self._playerlink == player then
                local restored_health = self._rf_wreath_loaded_health
                self._rf_wreath_loaded_health = nil
                refresh_abigail(self, restored_health)
            end
        end)
    end

    local combat = ghost.components.combat
    local calc_damage = combat.CalcDamage
    combat.CalcDamage = function(self, ...)
        local damage, special = calc_damage(self, ...)
        local bonuses = abigail_bonuses(ghost)
        if bonuses ~= nil and ghost:HasTag("shadow_aligned") then
            damage = damage * (1 + bonuses.shadow_damage)
        end
        return damage, special
    end
end

function M.InstallElixir(buff)
    local apply_skill = buff.buff_skill_modifier_fn
    buff.buff_skill_modifier_fn = function(self, giver, target)
        apply_skill(self, giver, target)
        local bonuses = target:HasTag("player") and worn_bonuses(target)
        if bonuses and bonuses.elixir > 0 then
            local timer = self.components.timer
            timer:SetTimeLeft(
                "decay",
                timer:GetTimeLeft("decay") + self.potion_tunings.DURATION_PLAYER * bonuses.elixir
            )
        end
    end
end

return M
