package.path = "wyrdsmith/scripts/?.lua;" .. package.path

EQUIPSLOTS = { HEAD = "head", BODY = "body", HANDS = "hands" }
FRAMES = 1 / 30
function GetTime()
    return 0
end
function Class(init)
    local class = {}
    class.__index = class
    return setmetatable(class, {
        __call = function(kind, inst)
            local object = setmetatable({}, kind)
            init(object, inst)
            return object
        end,
    })
end
function SpawnPrefab(prefab)
    assert(prefab == "shadow_shield3")
end

-- The incoming integration does not use this test's follow-up damage stubs.
package.loaded["components/spdamageutil"] = {}
package.loaded["randomforge/history/boss_history"] = {}
local Endgame = require("randomforge/equipment/endgame_sets")
local Shield = require("randomforge/equipment/voidcloth_shield")
local Vitality = require("components/rf_vitality")
local Rules = require("randomforge/equipment/endgame_set_rules")
local Version = require("randomforge/equipment/coverage_extended_rules").version
local Tooltip = require("randomforge/presentation/tooltip")
local BloodOverlay = require("randomforge/presentation/voidcloth_shield_blood_overlay")

local function near(actual, expected)
    assert(math.abs(actual - expected) < 1e-6, ("%g ~= %g"):format(actual, expected))
end

local function entity()
    local inst = { tags = {}, components = {}, callbacks = {} }
    function inst:IsValid()
        return true
    end
    function inst:HasTag(tag)
        return self.tags[tag] == true
    end
    function inst:AddTag(tag)
        self.tags[tag] = true
    end
    function inst:RemoveTag(tag)
        self.tags[tag] = nil
    end
    function inst:ListenForEvent(event, callback, source)
        if source == nil then
            self.callbacks[event] = self.callbacks[event] or {}
            table.insert(self.callbacks[event], callback)
        end
    end
    function inst:RemoveEventCallback() end
    function inst:DoTaskInTime()
        return true
    end
    function inst:DoPeriodicTask()
        self.tasks = (self.tasks or 0) + 1
    end
    function inst:PushEvent(event, data)
        for _, callback in ipairs(self.callbacks[event] or {}) do
            callback(self, data)
        end
    end
    return inst
end

local function equip(prefab)
    local item = entity()
    item.prefab = prefab
    item.components.rf_identity = {
        record = { quality = 8, versions = { coverage_specials = Version } },
        IsQuarantined = function()
            return false
        end,
    }
    return item
end

local function make_player(gear)
    local player = entity()
    local health = { currenthealth = 150, maxhealth = 150, penalty = 0, events = {} }
    function health:SetMaxHealth(maximum)
        self.currenthealth, self.maxhealth = maximum, maximum
    end
    function health:IsDead()
        return self.currenthealth <= 0
    end
    function health:DoDelta(amount, overtime, cause, ignore_invincible, afflicter, ignore_absorb)
        if self.deltamodifierfn ~= nil then
            amount = self.deltamodifierfn(player, amount, overtime, cause, ignore_invincible, afflicter, ignore_absorb)
        end
        self.currenthealth = math.max(0, math.min(self.maxhealth, self.currenthealth + amount))
        self.events[#self.events + 1] = { amount = amount, max = self.maxhealth }
        return amount
    end
    function health:ForceUpdateHUD()
        self:DoDelta(0, true)
    end
    local combat = {}
    function combat:IsAlly()
        return false
    end
    function combat:GetAttacked_Internal(attacker, damage)
        local delta = health:DoDelta(-damage, nil, "enemy", nil, attacker)
        player:PushEvent("attacked", { attacker = attacker, damageresolved = -delta })
        return delta
    end
    function combat:DoAttack() end
    function combat:CalcDamage() end
    player.components.health = health
    player.components.combat = combat
    player.components.inventory = {
        GetEquippedItem = function(_, slot)
            return gear[slot]
        end,
    }
    player.components.rf_vitality = Vitality(player)
    player.components.rf_vitality:Refresh()
    return player, health, combat
end

local void_scythe = equip("voidcloth_scythe")
local gear = { head = equip("voidclothhat"), body = equip("armor_voidcloth"), hands = void_scythe }
local player, health, combat = make_player(gear)
Endgame.Install(player)
local state, first_attack = player._rf_endgame_sets, combat.DoAttack
assert(void_scythe:HasTag(Rules.paired_weapon_tag))
Endgame.Install(player)
assert(player._rf_endgame_sets == state and combat.DoAttack == first_attack and player.tasks == 1)
assert(#player.callbacks.attacked == 1 and #player.callbacks.unequip == 2)
local attack_flashes, original_attacks = 0, 0
BloodOverlay.InstallPlayer(player)
player:ListenForEvent("rf_voidcloth_shield_attack_flash", function()
    attack_flashes = attack_flashes + 1
end)
player:ListenForEvent("attacked", function()
    original_attacks = original_attacks + 1
end)
for _ = 1, 16 do
    Shield.OnHit(state.shield, health, player.components.rf_vitality, 8, 0)
end
near(state.shield.amount, 135)
near(health.maxhealth, 116.25)
assert(#health.events > 0, "purchase must continue publishing HUD updates")
state.scythe.layers = 16

local enemy, fire = entity(), entity()
health.events = {}
near(combat:GetAttacked_Internal(enemy, 40), 0)
assert(#health.events == 1)
near(health.events[1].max, 126.25)
near(health.currenthealth, 116.25)
near(state.shield.amount, 95)
assert(state.scythe.layers == 16)
assert(attack_flashes == 0 and original_attacks == 1)
health:DoDelta(-5, false, "campfire", nil, fire)
assert(state.scythe.layers == 16 and state.void_hat.pending == nil)
near(state.shield.amount, 95)
health.events = {}
near(combat:GetAttacked_Internal(enemy, 120), -25)
assert(#health.events == 1)
near(health.maxhealth, 150)
near(health.currenthealth, 86.25)
near(state.shield.amount, 0)
assert(state.scythe.layers == 0 and state.void_hat.pending ~= nil)
assert(attack_flashes == 1 and original_attacks == 2)
player:PushEvent("attacked", { redirected = enemy })
assert(attack_flashes == 1 and original_attacks == 3)
player:PushEvent("attacked", { attacker = enemy })
assert(attack_flashes == 2 and original_attacks == 4)

player:PushEvent("onremove")
assert(not void_scythe:HasTag(Rules.paired_weapon_tag))

local lunar, lunar_health, lunar_combat = make_player({ head = equip("lunarplanthat") })
Endgame.Install(lunar)
lunar_health:DoDelta(-10, false, "campfire", nil, fire)
assert(lunar._rf_endgame_sets.lunar_hat.loss == nil)
lunar_combat:GetAttacked_Internal(enemy, 12)
assert(lunar._rf_endgame_sets.lunar_hat.loss == 12)

local unsupported, _, old_combat = make_player({})
old_combat.GetAttacked_Internal = nil
Endgame.Install(unsupported)
assert(unsupported._rf_endgame_sets == nil and next(unsupported.callbacks.attacked or {}) == nil)

local history = Tooltip.HistoryLines("voidcloth_scythe", 8, 10, 9, nil, "unknown", false, "paired line")
assert(history[1]:find("低生命", 1, true) and history[2] == "paired line")

print("endgame combat integration passed")
