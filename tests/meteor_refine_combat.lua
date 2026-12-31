package.path = "wyrdsmith/scripts/?.lua;" .. package.path

package.loaded["randomforge/equipment/quality_rules"] = {}
package.loaded["randomforge/equipment/planar_effect"] = {}
package.loaded["randomforge/refinement/ore_effects"] = { InstallPlayer = function() end }
package.loaded["randomforge/history/boss_history"] = {
    WithSource = function(_, fn, ...)
        return fn(...)
    end,
}
package.loaded["randomforge/equipment/lighter_state"] = { CombatEpoch = function() end }

local Refine = require("randomforge/refinement/meteor_refinement")
local Slots = require("randomforge/refinement/slot_rules")

EQUIPSLOTS = { HANDS = "hands" }
GetTime = function()
    return 0
end
IsRangedWeapon = function()
    return false
end
local splash_fx = 0
SpawnPrefab = function(prefab)
    assert(prefab == "rf_meteor_embers_fx")
    return {
        Transform = {
            SetPosition = function(_, x, y, z)
                assert(x == 2 and y == 0.45 and z == 1)
                splash_fx = splash_fx + 1
            end,
        },
    }
end

local item = {
    prefab = "lighter",
    HasTag = function()
        return false
    end,
    components = {
        weapon = {},
        rf_identity = {
            IsQuarantined = function()
                return false
            end,
            record = { meteor_refine = Slots.ForOre("rf_meteor_dragonfly_3") },
        },
    },
}
local target = {
    IsValid = function()
        return true
    end,
    Transform = {
        GetWorldPosition = function()
            return 0, 0, 0
        end,
    },
}
local splash_total = 0
local neighbor = {
    IsValid = target.IsValid,
    Transform = {
        GetWorldPosition = function()
            return 2, 0, 1
        end,
    },
    HasTag = function(_, tag)
        return tag == "hostile"
    end,
    components = {
        combat = {
            GetAttacked = function(_, _, damage)
                splash_total = splash_total + damage
            end,
        },
    },
}
TheSim = {
    FindEntities = function()
        return { neighbor }
    end,
}

local capture
local has_direct_hit = false
local player = {
    prefab = "willow",
    IsValid = target.IsValid,
    components = {
        inventory = {
            GetEquippedItem = function(_, slot)
                assert(slot == EQUIPSLOTS.HANDS)
                return item
            end,
        },
    },
    ListenForEvent = function(self, event, fn, source)
        if event == "attacked" then
            assert(source == target and capture == nil)
            capture = function(data)
                fn(self, data)
            end
        end
    end,
    RemoveEventCallback = function(_, event, _, source)
        assert(event == "attacked" and source == target)
        capture = nil
    end,
}
local combat = {
    CanTarget = function()
        return true
    end,
    IsAlly = function()
        return false
    end,
    DoAttack = function(_, victim, weapon)
        -- MinionSpawner announces the death before Combat emits the actual hit.
        capture(nil)
        if has_direct_hit then
            capture({
                attacker = player,
                weapon = weapon,
                from_doattack = true,
                damageresolved = 20,
                original_damage = 20,
            })
        end
        return victim
    end,
}
player.components.combat = combat
Refine.InstallPlayer(player)

for _ = 1, 3 do
    assert(combat:DoAttack(target, item) == target)
    assert(capture == nil and splash_total == 0 and splash_fx == 0)
end
has_direct_hit = true
for _ = 1, 2 do
    assert(combat:DoAttack(target, item) == target)
    assert(capture == nil and splash_total == 0 and splash_fx == 0)
end
assert(combat:DoAttack(target, item) == target)
assert(capture == nil and splash_total == 12 and splash_fx == 1)
print("meteor refinement combat checks passed")
