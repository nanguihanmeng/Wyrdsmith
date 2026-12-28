package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local Loadout = require("randomforge/equipment/endgame_set_loadout")
local LunarHat = require("randomforge/equipment/lunarplant_hat_trait")
local Shield = require("randomforge/equipment/voidcloth_shield")
local VoidArmor = require("randomforge/equipment/voidcloth_armor_trait")
local VoidHat = require("randomforge/equipment/voidcloth_hat_trait")
local Scythe = require("randomforge/equipment/voidcloth_scythe_trait")
local Sword = require("randomforge/equipment/lunarplant_sword_trait")
local Tooltip = require("randomforge/presentation/endgame_set_tooltip")
local Extended = require("randomforge/equipment/coverage_extended_rules")

local function equal(actual, expected)
    assert(math.abs(actual - expected) < 1e-6, tostring(actual) .. " expected " .. tostring(expected))
end

EQUIPSLOTS = { HEAD = "head", BODY = "body", HANDS = "hands" }

local function item(prefab, quality)
    return {
        prefab = prefab,
        IsValid = function()
            return true
        end,
        HasTag = function(self, tag)
            return self[tag] == true
        end,
        components = {
            rf_identity = {
                IsQuarantined = function(self)
                    return self.quarantine == true
                end,
                record = { quality = quality, versions = { coverage_specials = Extended.version } },
            },
        },
    }
end

local scythe = item("voidcloth_scythe", 8)
local slots = {
    head = item("voidclothhat", 6),
    body = item("armor_voidcloth", 7),
    hands = scythe,
}
local inventory = {
    GetEquippedItem = function(_, slot)
        return slots[slot]
    end,
}
local gear = Loadout.Read(inventory)
assert(gear.void_pair == 6 and gear.weapon_quality == 8)
slots.body.components.rf_identity.quarantine = true
assert(Loadout.Read(inventory).void_pair == 0)
slots.body = item("armor_lunarplant_husk", 8)
slots.head = item("lunarplanthat", 7)
assert(Loadout.Read(inventory).lunar_pair == 7)
slots.body.broken = true
assert(Loadout.Read(inventory).lunar_pair == 0)

assert(Tooltip.PairedWeaponLine(scythe, 8) == nil)
scythe.rf_endgame_weapon_paired = true
assert(Tooltip.PairedWeaponLine(scythe, 8):find("16", 1, true))

local health = { currenthealth = 150 }
local vitality = { maximum = 150, reserve = 0 }
function vitality:GetUnreservedMax()
    return self.maximum
end
function vitality:SetLifeReserve(amount, current)
    self.reserve = amount
    health.currenthealth = current or health.currenthealth
end

local shield, layers = {}, {}
Scythe.Refresh(layers, scythe, 8, true, 0)
for hit = 1, 18 do
    Shield.OnHit(shield, health, vitality, 8, hit)
    Scythe.OnHit(layers, true, hit)
end
equal(shield.amount, 135)
equal(vitality.reserve, 33.75)
equal(health.currenthealth, 116.25)
equal(layers.layers, 16)
equal(Scythe.Multiplier(layers, 8, 0.25), 2.1)
equal(Scythe.Multiplier(layers, 8, 0.15), 2.1)

local fx_count = 0
function SpawnPrefab(prefab)
    assert(prefab == "shadow_shield3")
    fx_count = fx_count + 1
end

equal(Shield.Absorb(shield, {}, vitality, 55, 19), 0)
equal(shield.amount, 80)
equal(vitality.reserve, 20)
equal(Shield.Absorb(shield, {}, vitality, 80, 20), 0)
equal(vitality.reserve, 0)
equal(shield.amount, 0)
equal(health.currenthealth, 116.25)
assert(fx_count == 2)
Scythe.Refresh(layers, scythe, 8, false, 20)
equal(layers.layers, 8)
Scythe.Refresh(layers, scythe, 8, false, 30)
equal(layers.layers, 0)

health.currenthealth = 37.5
Shield.OnHit(shield, health, vitality, 8, 30)
equal(shield.amount, 0)
health.currenthealth = 38
Shield.OnHit(shield, health, vitality, 8, 31)
equal(shield.amount, 2)
equal(health.currenthealth, 37.5)
Shield.Refresh(shield, vitality, 8, 121)
equal(shield.amount, 0)
equal(vitality.reserve, 0)

health.currenthealth = 150
Shield.OnHit(shield, health, vitality, 8, 122)
vitality.maximum = 120
Shield.Refresh(shield, vitality, 8, 123)
equal(shield.amount, 0)
equal(vitality.reserve, 0)

local sanity = {
    IsLunacyMode = function()
        return false
    end,
    GetPercentWithPenalty = function()
        return 1
    end,
}
equal(Sword.Multiplier(8, sanity, true), 1.45)
equal(Sword.Multiplier(8, sanity, false), 1.36)
equal(Sword.Multiplier(8, nil, false), 1.216)

local lunar_hat = { ready = 20 }
LunarHat.OnDamage(lunar_hat, 30, 16)
LunarHat.ClearPending(lunar_hat)
assert(lunar_hat.loss == nil and lunar_hat.time == nil and lunar_hat.ready == 20)

local void_armor = {}
equal(VoidArmor.Reduce(void_armor, 20, 150, 8, 1), 20)
equal(VoidArmor.Reduce(void_armor, 20, 150, 8, 2), 20)
local cooldown = void_armor.ready
assert(void_armor.remaining == 2 and cooldown == 12)
VoidArmor.ClearPending(void_armor)
equal(VoidArmor.Reduce(void_armor, 20, 150, 8, 3), 20)
assert(void_armor.ready == cooldown and void_armor.remaining == nil)

local now, busy, multiplier = 0, true, 1
FRAMES = 1 / 30
function GetTime()
    return now
end

slots.head = item("voidclothhat", 8)
local callbacks = {}
local actor = {
    components = {
        inventory = inventory,
        locomotor = {
            SetExternalSpeedMultiplier = function(_, _, _, value)
                multiplier = value
            end,
            RemoveExternalSpeedMultiplier = function()
                multiplier = 1
            end,
        },
    },
    sg = {
        HasStateTag = function(_, tag)
            return tag == "busy" and busy
        end,
    },
    ListenForEvent = function(_, event, fn)
        callbacks[event] = fn
    end,
}
local hat = {}
local enemy = {}
VoidHat.Listen(actor, hat, function(_, attacker)
    return attacker == enemy
end)
callbacks.attacked(actor, { attacker = enemy, damageresolved = 0 })
callbacks.newstate(actor, { statename = "hit" })
VoidHat.Update(hat, actor, 8, now)
equal(multiplier, 1)
now, busy = 0.5, false
VoidHat.Update(hat, actor, 8, now)
equal(multiplier, 1.25)
VoidHat.Update(hat, actor, 0, now)
equal(multiplier, 1)

print("endgame sets passed")
