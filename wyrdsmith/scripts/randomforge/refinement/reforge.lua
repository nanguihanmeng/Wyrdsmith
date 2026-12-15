local Rules = require("randomforge/equipment/quality_rules")
local History = require("randomforge/history/history_data")
local BossHistory = require("randomforge/history/boss_history")
local Durability = require("randomforge/equipment/durability")
local Language = require("randomforge/language")
local WreathRules = require("randomforge/equipment/wreath_rules")
local Equipment = require("randomforge/refinement/reforge_equipment")
local IdentityState = require("randomforge/equipment/identity_state")

local M = {
    prefab = "rf_forge_remnant",
    version = "equipment-reforge-1.2",
}
local base_cost = {
    { "livinglog", 4, "活木头", "Living Log" },
    { "purplegem", 2, "紫宝石", "Purple Gem" },
    { "gears", 2, "齿轮", "Gears" },
}

function M.GemCost(count)
    count = count or 0
    if count < 5 then
        return 0
    end
    -- At the growth cap, keep the established repeat-reforge price.
    return count < Durability.max_reforges and 2 or 1
end

function M.Cost(count)
    local cost = { unpack(base_cost) }
    local gems = M.GemCost(count)
    if gems > 0 then
        cost[#cost + 1] = { "opalpreciousgem", gems, "彩虹宝石", "Iridescent Gem" }
    end
    return cost
end

function M.CostText(count)
    local parts = {}
    for index, row in ipairs(M.Cost(count)) do
        parts[index] = Language.Text(row[3], row[4]) .. "×" .. row[2]
    end
    return table.concat(parts, " / ", 1, 2) .. "\n" .. table.concat(parts, " / ", 3)
end

local function pack(...)
    return { n = select("#", ...), ... }
end

function M.Tier(quality)
    return quality == 8 and 3 or quality >= 6 and 2 or 1
end

function M.Validate(record)
    return type(record) == "table"
        and record.schema == 1
        and type(record.prefab) == "string"
        and Rules.supported[record.prefab] == true
        and Rules.ValidateRecord(record.identity, record.prefab)
        and (record.history == nil or type(record.history) == "table")
end

function M.AddBoss(record, key)
    if record.history ~= nil and not History.Validate(record.history) then
        return false
    end
    local updated = History.AddKill(record.history, key)
    if updated == nil then
        return false
    end
    record.history = updated
    return true
end

local function consume(inst, previous, component, amount, ...)
    local identity = inst.components.rf_identity
    local record = {
        schema = 1,
        prefab = inst.prefab,
        identity = identity:GetIdentity(),
        history = inst.components.rf_history:OnSave(),
    }
    local inventoryitem = inst.components.inventoryitem
    local holder = inventoryitem and inventoryitem:GetGrandOwner() or inst
    local position = holder:GetPosition()
    local result = pack(pcall(previous, component, amount, ...))
    local removed = not inst:IsValid()
    -- The boomerang finishes with an animation before its native removal.
    local deferred = not removed
        and inst.prefab == "boomerang"
        and component:GetUses() == 0
        and inst.AnimState:IsCurrentAnimation("used")
    if (removed or deferred) and M.Validate(record) then
        TheWorld.components.rf_reforge_recovery:Recover(inst, record, position, deferred)
    end
    if not result[1] then
        error(result[2], 0)
    end
    return unpack(result, 2, result.n)
end

local function assigned(inst)
    local id = inst.components.rf_identity
    return inst:IsValid() and id ~= nil and id:IsAssigned() and not id:IsQuarantined()
end

function M.CanOffer(inst)
    if inst.prefab == M.prefab then
        return inst._rf_remnant_source ~= nil and inst._rf_remnant_source:value() ~= ""
    end
    return Equipment.Profile(inst) ~= nil and IdentityState.Read(inst) ~= nil
end

function M.Install(inst)
    if inst.prefab == "lighter" then
        local fuel = inst.components.fueled
        local previous = fuel.DoDelta
        fuel.DoDelta = function(self, amount, ...)
            if self.currentfuel > 0 and self.currentfuel + amount <= 0 and assigned(inst) then
                return consume(inst, previous, self, amount, ...)
            end
            return previous(self, amount, ...)
        end
        return
    end
    if inst.prefab == "nightstick" then
        local fueled = inst.components.fueled
        if fueled ~= nil then
            local previous = fueled.DoUpdate
            fueled.DoUpdate = function(self, dt, ...)
                if
                    self.consuming
                    and self.currentfuel > 0
                    and dt * self.rate * self.rate_modifiers:Get() >= self.currentfuel
                    and assigned(inst)
                then
                    return consume(inst, previous, self, dt, ...)
                end
                return previous(self, dt, ...)
            end
        end
        return
    end
    if inst.prefab == WreathRules.prefab or inst.prefab == "hambat" then
        local perish = inst.components.perishable
        local previous = perish.Perish
        perish.Perish = function(self, ...)
            if assigned(inst) and (inst.prefab ~= "hambat" or (self.perishremainingtime or math.huge) <= 0) then
                return consume(inst, previous, self, ...)
            end
            return previous(self, ...)
        end
        return
    end
    local uses = inst.components.finiteuses
    if uses ~= nil then
        local previous = uses.Use
        uses.Use = function(self, amount, ...)
            local remaining = self:GetUses()
            if remaining > 0 and (amount or 1) >= remaining and assigned(inst) then
                return consume(inst, previous, self, amount, ...)
            end
            return previous(self, amount, ...)
        end
    end
    local armor = inst.components.armor
    if armor ~= nil then
        local previous = armor.TakeDamage
        armor.TakeDamage = function(self, amount, ...)
            if
                not self.indestructible
                and not self.keeponfinished
                and self.condition > 0
                and amount * self.conditionlossmultipliers:Get() >= self.condition
                and assigned(inst)
            then
                return consume(inst, previous, self, amount, ...)
            end
            return previous(self, amount, ...)
        end
    end
end

local station_tag = "rf_reforge_station"
M.station_tag = station_tag

function M.CanUseStation(player, station)
    if
        station == nil
        or not station:IsValid()
        or not station:HasTag(station_tag)
        or station:IsInLimbo()
        or not player:IsValid()
        or player:HasTag("playerghost")
        or not player:IsNear(station, TUNING.RESEARCH_MACHINE_DIST)
    then
        return false
    end
    if not TheWorld.ismastersim then
        return true
    end
    local prototyper = station.components.prototyper
    return station.prefab == "researchlab2" and prototyper ~= nil and prototyper:CanUsePrototyper(player)
end

function M.FindStation(player)
    local x, y, z = player.Transform:GetWorldPosition()
    for _, station in ipairs(TheSim:FindEntities(x, y, z, TUNING.RESEARCH_MACHINE_DIST, { station_tag })) do
        if M.CanUseStation(player, station) then
            return station
        end
    end
end

local function stack_size(item)
    local stack = item.components.stackable
    return stack and stack:StackSize() or 1
end

local function take(inventory, source, count, reserved, containers)
    local whole = count == stack_size(source)
    local unit = inventory:RemoveItem(source, whole, containers)
    if unit == nil or not unit:IsValid() or unit.components.inventoryitem:IsHeld() then
        return false
    end
    reserved[#reserved + 1] = unit
    return unit.prefab == source.prefab and stack_size(unit) == (whole and count or 1) and stack_size(unit) or false
end

local function deliver(inventory, item, position)
    local ok, reason = pcall(inventory.GiveItem, inventory, item, nil, position)
    if item:IsValid() and not item.components.inventoryitem:IsHeld() then
        item:ReturnToScene()
        item.Transform:SetPosition(position:Get())
    end
    if not ok then
        print("[RandomForge] reforge delivery: " .. tostring(reason))
    end
    return item:IsValid()
end

local function restore(item, record)
    local id, history = item.components.rf_identity, item.components.rf_history
    if id == nil or history == nil or id:IsAssigned() or id:IsQuarantined() then
        return false
    end
    local identity = Rules.Copy(record.identity)
    Durability.AdvanceReforge(identity, item.prefab)
    id:OnLoad(identity)
    id:LoadPostPass()
    if not id:IsAssigned() or id:IsQuarantined() then
        return false
    end
    history:OnLoad(record.history)
    return true
end

local function restore_original(identity, before, condition, wear, identity_changed)
    local item = identity.inst
    identity.record = before
    local effects_restored = true
    if identity_changed then
        local applied, result = pcall(identity.Apply, identity)
        effects_restored = applied and result == true
        if not effects_restored and Durability.HasReforgeGrowth(item.prefab) and not Durability.Apply(identity) then
            return false, "previous durability unavailable"
        end
    end
    local components = item.components
    if condition ~= components.armor and condition ~= components.finiteuses and condition ~= components.fueled then
        return false, "original wear component unavailable"
    end
    if condition:GetPercent() ~= wear.percent then
        condition:SetPercent(wear.percent)
    end
    if components.forgerepairable ~= nil then
        components.forgerepairable:SetRepairable(wear.repairable)
    end
    if
        not item:IsValid()
        or math.abs(condition:GetPercent() - wear.percent) > 0.000001
        or item:HasTag("broken") ~= wear.is_broken
    then
        return false, "original wear or broken state could not be restored"
    end
    return effects_restored, "previous equipment effects could not be reapplied"
end

-- Keep materials as inventory entities until the selected equipment has been restored.
local function reserve_cost(inventory, cost, reserved, can_use_station)
    for _, row in ipairs(cost) do
        local prefab, remaining = row[1], row[2]
        while remaining > 0 do
            if not can_use_station() then
                return false
            end
            local source, count = next(inventory:GetCraftingIngredient(prefab, remaining))
            if source == nil or not source:IsValid() or count <= 0 or count > remaining then
                return false
            end
            local amount = take(inventory, source, count, reserved, true)
            if not amount then
                return false
            end
            remaining = remaining - amount
        end
    end
    return true
end

function M.Restore(action)
    if not TheWorld.ismastersim then
        return false
    end
    local player, input = action.doer, action.invobject
    if player == nil or not player:IsValid() or not player:HasTag("player") or input == nil or not input:IsValid() then
        return false
    end
    local inventory = player.components.inventory
    local holder = input.components.inventoryitem
    local remnant = input.prefab == M.prefab
    local record = remnant and input._rf_forge_record
    local profile = Equipment.Profile(input)
    local condition = profile and Equipment.Component(input, profile)
    local identity = not remnant and input.components.rf_identity
    if
        inventory == nil
        or player._rf_reforging
        or input._rf_reforging
        or holder == nil
        or holder:GetGrandOwner() ~= player
        or (remnant and not M.Validate(record))
        or (not remnant and (not condition or not assigned(input)))
    then
        return false
    end
    local target = action.target
    local station = target
    if station == nil then
        station = M.FindStation(player)
        if station == nil then
            return false
        end
    elseif inventory:GetActiveItem() ~= input or not M.CanUseStation(player, station) then
        return false
    end
    local function can_use_station()
        return M.CanUseStation(player, station)
    end
    local function can_commit()
        return input:IsValid()
            and holder:GetGrandOwner() == player
            and (target == nil or inventory:GetActiveItem() == input)
            and can_use_station()
    end
    local before = identity and identity.record
    local cost = M.Cost(Durability.ReforgeCount(remnant and record.identity or before))
    for _, row in ipairs(cost) do
        if not inventory:Has(row[1], row[2], true) then
            return false
        end
    end

    local reserved, product, wear = {}
    local identity_changed = false
    local position = player:GetPosition()
    if not TheWorld.Map:IsPassableAtPoint(position:Get()) then
        position = station:GetPosition()
    end
    player._rf_reforging, input._rf_reforging = true, true
    local ok, success = pcall(function()
        -- Removing an ingredient can trigger inventory callbacks that change the active item.
        if not reserve_cost(inventory, cost, reserved, can_use_station) or not can_commit() then
            return false
        end
        if remnant then
            product = SpawnPrefab(record.prefab)
            return product ~= nil
                and restore(product, record)
                and can_commit()
                and take(inventory, input, 1, reserved, false) == 1
                and can_use_station()
                and deliver(inventory, product, position)
        end
        if
            identity.record ~= before
            or Equipment.Profile(input) ~= profile
            or Equipment.Component(input, profile) ~= condition
        then
            return false
        end
        local forge = input.components.forgerepairable
        wear = {
            percent = condition:GetPercent(),
            is_broken = input:HasTag("broken"),
            repairable = forge ~= nil and forge.repairable or false,
        }
        -- Native and compatibility callbacks must succeed before any reforge growth is applied.
        if
            not Equipment.Restore(input, profile, player)
            or not can_commit()
            or identity.record ~= before
            or Equipment.Component(input, profile) ~= condition
        then
            return false
        end
        local advanced = identity:GetIdentity()
        Durability.AdvanceReforge(advanced, input.prefab)
        identity.record = advanced
        identity_changed = true
        return identity:Apply()
    end)
    if ok and success then
        if remnant then
            BossHistory.TransferWeapon(input, product)
        end
        for _, unit in ipairs(reserved) do
            unit:Remove()
        end
        if identity then
            local published, reason = pcall(identity.Publish, identity)
            if not published then
                print("[RandomForge] reforge publication: " .. tostring(reason))
            end
        end
    else
        if wear ~= nil and input:IsValid() then
            local restored, restored_state, reason =
                pcall(restore_original, identity, before, condition, wear, identity_changed)
            if not restored or not restored_state then
                print("[RandomForge] reforge rollback: " .. tostring(restored and reason or restored_state))
            end
        end
        if product ~= nil and product:IsValid() then
            product:Remove()
        end
        for _, unit in ipairs(reserved) do
            if unit:IsValid() and not unit.components.inventoryitem:IsHeld() then
                deliver(inventory, unit, position)
            end
        end
        if not ok then
            print("[RandomForge] reforge rejected: " .. tostring(success))
        end
    end
    player._rf_reforging, input._rf_reforging = nil, nil
    return ok and success == true
end

return M
