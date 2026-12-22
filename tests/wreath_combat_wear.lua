package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local Wreath = require("randomforge/equipment/wraith_wreath")

EQUIPSLOTS = { HEAD = "head" }
TUNING = { TOTAL_DAY_TIME = 480 }
local now = 0
function GetTime()
    return now
end

function math.clamp(value, minimum, maximum)
    return math.max(minimum, math.min(value, maximum))
end

local function noop() end

local function near(value, expected)
    assert(math.abs(value - expected) < 1e-8, tostring(value) .. " ~= " .. tostring(expected))
end

local function setup(quality)
    local item = {
        components = {},
        equipped = true,
        ListenForEvent = noop,
        RemoveEventCallback = noop,
        HasTag = function()
            return false
        end,
        AddTag = noop,
        RemoveTag = noop,
    }
    local armor = { multiplier = 1 }
    armor.conditionlossmultipliers = {
        Get = function()
            return armor.multiplier
        end,
    }
    function armor:InitCondition(amount)
        self.condition = amount
        self.maxcondition = amount
    end
    function armor:TakeDamage(amount)
        self:SetCondition(self.condition - amount * self.conditionlossmultipliers:Get())
    end
    function item:AddComponent(name)
        local component = armor
        if name == "waterproofer" then
            component = {
                SetEffectiveness = function(self, value)
                    self.effectiveness = value
                end,
            }
        elseif name == "insulator" then
            component = {
                SetSummer = function(self)
                    self.season = "summer"
                end,
                SetInsulation = function(self, value)
                    self.insulation = value
                end,
            }
        end
        assert(self.components[name] == nil)
        self.components[name] = component
        return component
    end
    function item:RemoveComponent(name)
        assert(self.components[name] ~= nil)
        self.components[name] = nil
    end
    item.components.perishable = {
        perishtime = 4800,
        percent = 1,
        GetPercent = function(self)
            return self.percent
        end,
        SetPercent = function(self, percent)
            self.percent = percent
        end,
        SetNewMaxPerishTime = function(self, t)
            self.perishtime = t
        end,
    }
    item.components.equippable = {
        dapperness = 1,
        IsEquipped = function()
            return item.equipped
        end,
    }
    item.components.inventoryitem = {}
    Wreath.InstallItem(item)
    if quality ~= nil then
        Wreath.Apply(item, quality, 0)
    end

    local inventory = {}
    function inventory:GetEquippedItem(slot)
        assert(slot == EQUIPSLOTS.HEAD)
        return item.equipped and item or nil
    end
    function inventory:ApplyDamage(wear, special)
        if self:GetEquippedItem(EQUIPSLOTS.HEAD) ~= nil then
            armor:TakeDamage(wear)
        end
        if self.fail then
            error("simulated inventory failure")
        end
        return 7, special
    end
    Wreath.InstallPlayer({ prefab = "wendy", components = { inventory = inventory }, ListenForEvent = noop })
    now = 0
    return item, armor, inventory
end

local item, armor, inventory = setup(2)
armor:TakeDamage(50)
near(armor.condition, 265)
now = 1.5
armor:TakeDamage(10)
near(armor.condition, 255)
now = 2
local incoming, special = inventory:ApplyDamage(10, "special")
assert(incoming == 7 and special == "special")
near(armor.condition, 245)
now = 7
inventory:ApplyDamage(10)
near(armor.condition, 243)
now = 11
armor:TakeDamage(10)
now = 13
inventory:ApplyDamage(50)
near(armor.condition, 183)

item, armor, inventory = setup(1)
armor.multiplier = 0
inventory:ApplyDamage(10)
near(armor.condition, 315)
armor.multiplier = 2
now = 1
inventory:ApplyDamage(10)
near(armor.condition, 295)
now = 4
inventory:ApplyDamage(0)
now = 7
inventory:ApplyDamage(100)
near(armor.condition, 216.25)
now = 8
inventory:ApplyDamage(1000)
near(armor.condition, 137.5)

item, armor, inventory = setup(2)
inventory.fail = true
assert(not pcall(inventory.ApplyDamage, inventory, 10))
armor:TakeDamage(10)
near(armor.condition, 295)
item.equipped = false
inventory.fail = false
inventory:ApplyDamage(50)
near(armor.condition, 295)

item, armor, inventory = setup(2)
item.components.perishable.SetPercent = function(self)
    self.SetPercent = noop
    armor:TakeDamage(10)
end
inventory:ApplyDamage(10)
near(armor.condition, 295)

item, armor, inventory = setup(2)
item.components.perishable.SetPercent = function(self)
    self.SetPercent = noop
    inventory:ApplyDamage(10)
end
inventory:ApplyDamage(10)
near(armor.condition, 303)

for _, quality in ipairs({ 1, 2, 8 }) do
    item = setup(quality)
    local waterproofer = item.components.waterproofer
    local insulator = item.components.insulator
    near(waterproofer.effectiveness, 0.30)
    assert(insulator.insulation == 60 and insulator.season == "summer")
    Wreath.Apply(item, quality, 0)
    assert(item.components.waterproofer == waterproofer and item.components.insulator == insulator)
    local other = {}
    item.components.waterproofer = other
    Wreath.Remove(item)
    Wreath.Remove(item)
    assert(item.components.waterproofer == other and item.components.insulator == nil)
end

item, armor, inventory = setup()
assert(item.components.waterproofer == nil and item.components.insulator == nil)
inventory:ApplyDamage(50)
near(armor.condition, 265)

print("Wreath combat wear passed.")
