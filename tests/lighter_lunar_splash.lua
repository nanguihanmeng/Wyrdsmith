package.path = "wyrdsmith/scripts/?.lua;" .. package.path

package.loaded["randomforge/equipment/quality_rules"] = {
    Multiplier = function()
        return 1
    end,
}
package.loaded["randomforge/history/boss_history"] = {
    WithSource = function(_, fn, ...)
        return fn(...)
    end,
}
local splash_positions = {}
package.loaded["randomforge/presentation/lighter_effects"] = {
    Hit = function() end,
    Splash = function(point)
        splash_positions[#splash_positions + 1] = point.x
    end,
}
package.loaded["randomforge/equipment/lighter_burn"] = {
    CanMark = function(_, enemy)
        return enemy:IsValid() and enemy.components.combat ~= nil
    end,
    Apply = function() end,
}

local Lighter = require("randomforge/equipment/willow_lighter")
local Config = require("randomforge/equipment/lighter_rules")

local function enemy(x)
    return {
        GUID = x,
        components = { combat = {} },
        valid = true,
        IsValid = function(self)
            return self.valid
        end,
        GetPosition = function()
            return { x = x, y = 0, z = 0 }
        end,
        GetDistanceSqToPoint = function(_, point)
            return (x - point.x) ^ 2
        end,
    }
end

local primary, first, removed_combat, removed_entity, replacement, excess =
    enemy(0), enemy(1), enemy(2), enemy(3), enemy(4), enemy(5)
TheSim = {
    FindEntities = function()
        return { excess, removed_combat, replacement, primary, removed_entity, first }
    end,
}
local hits = {}
local function register_hit(target)
    target.components.combat.GetAttacked = function(self, attacker, damage)
        assert(self == target.components.combat and attacker.prefab == "willow")
        assert(damage == Config.modes.lunar.damage * Config.lunar_splash)
        hits[#hits + 1] = target.GUID
        if target == first then
            removed_combat.components.combat = nil
            removed_entity.valid = false
        end
    end
end
for _, target in ipairs({ first, removed_combat, removed_entity, replacement, excess }) do
    register_hit(target)
end

local fuel_debit
local item = {
    prefab = "lighter",
    HasTag = function()
        return false
    end,
    IsValid = primary.IsValid,
    valid = true,
    components = {
        rf_identity = {
            IsQuarantined = function()
                return false
            end,
            record = { quality = 8, strength = 3 },
        },
        fueled = {
            IsEmpty = function()
                return false
            end,
            DoDelta = function(_, delta)
                fuel_debit = delta
            end,
        },
    },
}
local listener
local player = {
    prefab = "willow",
    valid = true,
    IsValid = primary.IsValid,
    ListenForEvent = function(_, event, fn)
        if event == "onhitother" then
            assert(listener == nil)
            listener = fn
        end
    end,
    RemoveEventCallback = function(_, event, fn)
        assert(event == "onhitother" and listener == fn)
        listener = nil
    end,
    components = {
        combat = {
            DoAttack = function()
                listener(nil, { target = primary, weapon = item, from_doattack = true, damageresolved = 20 })
                return primary
            end,
        },
    },
}
local projectile = {
    _rf_lighter_shot = { owner = player, item = item },
    GetPosition = primary.GetPosition,
    Transform = {
        GetRotation = function()
            return 0
        end,
    },
}

Lighter.InstallPlayer(player)
assert(player.components.combat:DoAttack(primary, item, projectile) == primary)
assert(table.concat(hits, ",") == "1,4")
assert(table.concat(splash_positions, ",") == "1,4")
assert(fuel_debit == -Config.modes.lunar.fuel and listener == nil)
print("Lunar lighter splash skips invalidated targets and fills their slots.")
