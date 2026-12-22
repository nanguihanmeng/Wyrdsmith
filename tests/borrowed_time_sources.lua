package.path = "wyrdsmith/scripts/?.lua;" .. package.path

EQUIPSLOTS = { HANDS = "hands" }
TUNING = { OLDAGE_HEALTH_SCALE = 1, WANDA_MAX_YEARS_OLD = 80 }
local now = 120
function GetTime()
    return now
end

Class = function(constructor)
    local class = {}
    class.__index = class
    return setmetatable(class, {
        __call = function(_, ...)
            local instance = setmetatable({}, class)
            constructor(instance, ...)
            return instance
        end,
    })
end

local BorrowedTime = require("components/rf_borrowed_time")

local function entity(prefab, tags, components)
    local inst = { prefab = prefab, tags = tags or {}, components = components or {}, listeners = {}, valid = true }
    function inst:IsValid()
        return self.valid
    end
    function inst:HasTag(tag)
        return self.tags[tag] == true
    end
    function inst:ListenForEvent(event, callback)
        self.listeners[event] = self.listeners[event] or {}
        self.listeners[event][callback] = true
    end
    function inst:RemoveEventCallback(event, callback)
        if self.listeners[event] ~= nil then
            self.listeners[event][callback] = nil
        end
    end
    function inst:DoTaskInTime(delay)
        return { due = now + delay, Cancel = function() end }
    end
    function inst:DoPeriodicTask(delay)
        return { due = now + delay, Cancel = function() end }
    end
    function inst:PushEvent(event, data)
        for callback in pairs(self.listeners[event] or {}) do
            callback(self, data)
        end
    end
    return inst
end

local function setup()
    local identity = {
        record = { quality = 8 },
        IsAssigned = function()
            return true
        end,
        IsQuarantined = function()
            return false
        end,
    }
    local weapon = {
        prefab = "pocketwatch_weapon",
        components = {
            fueled = {
                IsEmpty = function()
                    return false
                end,
            },
            rf_identity = identity,
        },
    }
    local player = entity("wanda", { player = true }, {})
    player.age_state = "old"
    player.player_classified = nil
    player.components.inventory = {
        GetEquippedItem = function(_, slot)
            assert(slot == EQUIPSLOTS.HANDS)
            return weapon
        end,
    }
    player.components.health = {
        currenthealth = 1,
        IsDead = function()
            return false
        end,
        IsInvincible = function(self)
            return self.invincible == true
        end,
    }
    player.is_teleporting = false
    local oldager = {
        damage_remaining = 0,
        GetCurrentYearPercent = function()
            return 0
        end,
        OnTakeDamage = function(self, amount, overtime, cause, ignore_invincible, afflicter, ignore_absorb)
            self.last_damage = {
                amount = amount,
                overtime = overtime,
                cause = cause,
                ignore_invincible = ignore_invincible,
                afflicter = afflicter,
                ignore_absorb = ignore_absorb,
            }
            return amount
        end,
    }
    player.components.oldager = oldager
    local combat = {
        allies = {},
        IsAlly = function(self, attacker)
            return self.allies[attacker] == true
        end,
    }
    combat.GetAttacked_Internal = function(_, attacker, damage)
        return oldager:OnTakeDamage(-damage, false, "combat", false, attacker, false)
    end
    player.components.combat = combat

    local borrowed = BorrowedTime(player)
    return player, borrowed, combat, oldager, weapon
end

local function attacker(prefab, tags, has_combat)
    return entity(prefab, tags, has_combat and { combat = {} } or {})
end

for _, prefab in ipairs({ "fused_shadeling_bomb", "fused_shadeling_quickfuse_bomb" }) do
    local player, borrowed, combat, oldager = setup()
    local bomb = attacker(prefab)
    combat:GetAttacked_Internal(bomb, 10)
    assert(borrowed.deferred == 10 and borrowed.expiry ~= nil, prefab)
    assert(oldager.last_damage.amount == 0 and oldager.last_damage.afflicter == bomb, prefab)
end

local player, borrowed, _, oldager = setup()
local beam = attacker("wagboss_beam_fx", nil, true)
oldager:OnTakeDamage(-8, false, "wagboss", nil, beam)
assert(borrowed.deferred == 8 and borrowed.expiry ~= nil)
assert(oldager.last_damage.amount == 0 and oldager.last_damage.afflicter == beam)

local continuous_player, continuous, _, continuous_oldager = setup()
local continuous_beam = attacker("wagboss_beam_fx", nil, true)
-- Build 768736 wagboss_beam.lua marks interim beam damage as overtime.
continuous_oldager:OnTakeDamage(-8, true, "wagboss", nil, continuous_beam)
assert(continuous.deferred == 0 and continuous.expiry == nil)
assert(continuous_oldager.last_damage.amount == -8)

local direct_player, direct, direct_combat, direct_oldager = setup()
local monster = attacker("hound", { monster = true }, true)
direct_combat:GetAttacked_Internal(monster, 6)
assert(direct.deferred == 6 and direct_oldager.last_damage.afflicter == monster)

local function assert_excluded(make_case)
    local target, borrowed_time, combat_component, aged = setup()
    local source, overtime, teleporting, invincible = make_case(target, combat_component)
    target.is_teleporting = teleporting == true
    target.components.health.invincible = invincible == true
    if source ~= nil then
        aged:OnTakeDamage(-5, overtime == true, "test", nil, source)
    else
        combat_component:GetAttacked_Internal(target, 5)
    end
    assert(borrowed_time.deferred == 0 and borrowed_time.expiry == nil)
    assert(aged.last_damage.amount == -5)
end

assert_excluded(function(target)
    return attacker("wilson", { player = true }, true)
end)
assert_excluded(function(target, combat_component)
    local ally = attacker("hound", { monster = true }, true)
    combat_component.allies[ally] = true
    return ally
end)
assert_excluded(function(target)
    return attacker("unknown_fx")
end)
assert_excluded(function(target)
    local invalid = attacker("hound", { monster = true }, true)
    invalid.valid = false
    return invalid
end)
assert_excluded(function(target)
    return target
end)
assert_excluded(function(target)
    return attacker("wagboss_beam_fx", nil, true), false, true
end)
assert_excluded(function(target)
    return attacker("wagboss_beam_fx", nil, true), false, false, true
end)

local unequipped_player, unequipped, _, unequipped_oldager, unequipped_weapon = setup()
unequipped_weapon.components.fueled.IsEmpty = function()
    return true
end
local direct_source = attacker("hound", { monster = true }, true)
unequipped_player.components.combat:GetAttacked_Internal(direct_source, 5)
assert(unequipped.deferred == 0 and unequipped.expiry == nil)
assert(unequipped_oldager.last_damage.amount == -5)

print("Borrowed-time bomb and beam damage sources passed.")
