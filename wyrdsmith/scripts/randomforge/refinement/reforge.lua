local Rules = require("randomforge/equipment/quality_rules")
local History = require("randomforge/history/history_data")
local BossHistory = require("randomforge/history/boss_history")
local Durability = require("randomforge/equipment/durability")
local Language = require("randomforge/language")
local WreathRules = require("randomforge/equipment/wreath_rules")

local M = {
    prefab = "rf_forge_remnant",
    version = "equipment-reforge-1.1",
    cost = {
        { "livinglog", 4, "活木头", "Living Log" },
        { "purplegem", 2, "紫宝石", "Purple Gem" },
        { "gears", 2, "齿轮", "Gears" },
        { "opalpreciousgem", 1, "彩虹宝石", "Iridescent Gem" },
    },
}

function M.CostText()
    local parts = {}
    for index, row in ipairs(M.cost) do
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

function M.Install(inst)
    if inst.prefab == WreathRules.prefab then
        local perish = inst.components.perishable
        local previous = perish.Perish
        perish.Perish = function(self, ...)
            if assigned(inst) then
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
    Durability.AdvanceReforge(identity)
    id:OnLoad(identity)
    id:LoadPostPass()
    if not id:IsAssigned() or id:IsQuarantined() then
        return false
    end
    history:OnLoad(record.history)
    return true
end

function M.Restore(action)
    if not TheWorld.ismastersim then
        return false
    end
    local player, remnant = action.doer, action.invobject
    if
        player == nil
        or not player:IsValid()
        or not player:HasTag("player")
        or remnant == nil
        or not remnant:IsValid()
        or remnant.prefab ~= M.prefab
    then
        return false
    end
    local inventory = player.components.inventory
    local record = remnant._rf_forge_record
    if
        inventory == nil
        or player._rf_reforging
        or remnant._rf_reforging
        or not M.Validate(record)
        or remnant.components.inventoryitem:GetGrandOwner() ~= player
    then
        return false
    end
    local station = action.target
    if station == nil then
        station = M.FindStation(player)
        if station == nil then
            return false
        end
    elseif inventory:GetActiveItem() ~= remnant or not M.CanUseStation(player, station) then
        return false
    end
    for _, row in ipairs(M.cost) do
        if not inventory:Has(row[1], row[2], true) then
            return false
        end
    end

    local reserved, product = {}
    local position = player:GetPosition()
    if not TheWorld.Map:IsPassableAtPoint(position:Get()) then
        position = station:GetPosition()
    end
    player._rf_reforging, remnant._rf_reforging = true, true
    local ok, success = pcall(function()
        product = SpawnPrefab(record.prefab)
        if product == nil or not restore(product, record) then
            return false
        end
        for _, row in ipairs(M.cost) do
            local remaining = row[2]
            while remaining > 0 do
                if not M.CanUseStation(player, station) then
                    return false
                end
                local source, count = next(inventory:GetCraftingIngredient(row[1], remaining))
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
        if
            not M.CanUseStation(player, station)
            or not remnant:IsValid()
            or remnant.components.inventoryitem:GetGrandOwner() ~= player
            or take(inventory, remnant, 1, reserved, false) ~= 1
            or not M.CanUseStation(player, station)
        then
            return false
        end
        if not deliver(inventory, product, position) then
            return false
        end
        return true
    end)
    if ok and success then
        BossHistory.TransferWeapon(remnant, product)
        for _, unit in ipairs(reserved) do
            unit:Remove()
        end
    else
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
    player._rf_reforging, remnant._rf_reforging = nil, nil
    return ok and success == true
end

return M
