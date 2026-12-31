package.path = "wyrdsmith/scripts/?.lua;" .. package.path

package.loaded["randomforge/equipment/quality_rules"] = {}
package.loaded["randomforge/equipment/planar_effect"] = {}
package.loaded["randomforge/refinement/ore_effects"] = { InstallPlayer = function() end }
package.loaded["randomforge/history/boss_history"] = {
    WithSource = function(_, fn, ...)
        return fn(...)
    end,
}

local Refine = require("randomforge/refinement/meteor_refinement")
local Slots = require("randomforge/refinement/slot_rules")
local Aggro = require("randomforge/refinement/dragonfly_aggro")

local now = 0
GetTime = function()
    return now
end
EQUIPSLOTS = { HANDS = "hands" }
TheWorld = { ismastersim = true }
IsRangedWeapon = function()
    return false
end

local function entity(prefab, x, y, z)
    local inst = { prefab = prefab, components = {}, listeners = {}, alive = true }
    function inst:IsValid()
        return true
    end
    function inst:IsInLimbo()
        return self.in_limbo == true
    end
    function inst:HasTag(tag)
        return tag == (prefab == "willow" and "player" or "hostile") or tag == "fueldepleted" and self.empty == true
    end
    function inst:ListenForEvent(name, fn, source)
        source = source or self
        source.listeners[name] = source.listeners[name] or {}
        source.listeners[name][fn] = self
    end
    function inst:RemoveEventCallback(name, fn, source)
        source = source or self
        source.listeners[name][fn] = nil
    end
    function inst:PushEvent(name, data)
        for fn, listener in pairs(self.listeners[name] or {}) do
            fn(listener, data)
        end
    end
    inst.Transform = {
        GetWorldPosition = function()
            return x, y, z
        end,
    }
    inst.components.health = {
        IsDead = function()
            return not inst.alive
        end,
    }
    return inst
end

local function weapon(prefab, ore)
    local item = entity(prefab)
    item.components.weapon = {}
    item.components.rf_identity = {
        IsQuarantined = function()
            return false
        end,
        record = { meteor_refine = ore and Slots.ForOre("rf_meteor_dragonfly_" .. ore) or nil },
    }
    return item
end

local function fixture()
    now = 0
    local a, b, neighbor = entity("eyeplant", 0, 0, 0), entity("spider", 0, 0, 0), entity("spider", 2, 0, 1)
    local player, lighter, spear, plain = entity("willow"), weapon("lighter", 3), weapon("spear", 1), weapon("spear")
    local fixture = { player = player, a = a, b = b, lighter = lighter, spear = spear, plain = plain }
    local damage, sparks = 0, 0
    local function install_monster(target)
        local combat = {
            inst = target,
            IsAlly = function()
                return false
            end,
            GetAttacked = function(_, _, amount)
                damage = damage + amount
            end,
            OnRemoveFromEntity = function() end,
        }
        target.components.combat = combat
        Refine.InstallCombat(combat)
    end
    install_monster(a)
    install_monster(b)
    install_monster(neighbor)
    TheSim = {
        FindEntities = function()
            return { neighbor }
        end,
    }
    SpawnPrefab = function(prefab)
        assert(prefab == "rf_meteor_embers_fx")
        return {
            Transform = {
                SetPosition = function(_, x, y, z)
                    assert(x == 2 and y == 0.45 and z == 1)
                    sparks = sparks + 1
                end,
            },
        }
    end
    local equipped = lighter
    player.components.inventory = {
        GetEquippedItem = function()
            return equipped
        end,
    }
    local combat = {
        CanTarget = function()
            return true
        end,
        IsAlly = function()
            return false
        end,
        DoAttack = function(_, victim, item, _, action)
            victim:PushEvent("attacked")
            if action == "miss" then
                return victim
            end
            if action == "kill" or action == "false_kill" then
                player:PushEvent("killed", { victim = victim, from_doattack = action == "kill" })
            end
            victim:PushEvent("attacked", {
                attacker = player,
                weapon = item,
                from_doattack = true,
                damageresolved = 20,
                original_damage = 20,
            })
            player:PushEvent(
                "onhitother",
                { target = victim, weapon = item, from_doattack = true, damageresolved = 20 }
            )
            return victim
        end,
    }
    player.components.combat = combat
    Refine.InstallPlayer(player)

    function fixture.equip(item)
        player:PushEvent("unequip", { item = equipped })
        equipped = item
    end
    function fixture.aggro(target, should_target)
        target.components.combat.target = should_target and player or nil
        target:PushEvent(should_target and "newcombattarget" or "droppedtarget")
    end
    function fixture.hit(time, target, expected, action)
        now = time
        damage, sparks = 0, 0
        assert(combat:DoAttack(target, equipped, nil, action) == target)
        assert(next(target.listeners.attacked or {}) == nil, "temporary hit listener leaked")
        assert(next(player.listeners.killed or {}) == nil, "temporary kill listener leaked")
        assert(
            damage == expected and sparks == (expected > 0 and 1 or 0),
            string.format("at %.2f expected %g, got %g", time, expected, damage)
        )
    end
    return fixture
end

local f = fixture()
f.hit(3.99, f.a, 0, "miss")
f.hit(4, f.a, 12)
f.hit(4.5, f.a, 0)
f.hit(5, f.a, 0)
f.hit(5.5, f.a, 12)
f.hit(6, f.a, 0)
f.hit(6.5, f.b, 0)
f.hit(7, f.a, 0)
f.hit(7.5, f.b, 0)
f.hit(8, f.b, 0)
f.hit(8.5, f.b, 12)

f = fixture()
f.hit(4, f.a, 12, "kill")
f.hit(4.2, f.b, 12)
f.hit(4.4, f.b, 0)
f.hit(4.5, f.b, 0)
f.hit(4.6, f.b, 12, "kill")
f.hit(4.7, f.a, 12)
f.hit(4.8, f.a, 0, "false_kill")
f.hit(4.9, f.b, 0)
f.hit(5, f.a, 0, "kill")
f.hit(5.1, f.b, 12)
f.hit(5.2, f.a, 0)

f = fixture()
f.aggro(f.a, true)
f.aggro(f.b, true)
f.hit(4, f.a, 0)
now = 5
f.aggro(f.a, false)
f.hit(10, f.b, 0)
f.aggro(f.b, false)
f.hit(13.99, f.a, 0)
f.hit(14, f.b, 0)
f.hit(18, f.a, 12)
f.hit(18.5, f.a, 0)
f.hit(19, f.a, 0)
f.aggro(f.b, true)
f.hit(22.51, f.a, 0)
f.hit(23, f.a, 0)
f.hit(23.5, f.a, 12)
f.b.components.combat:OnRemoveFromEntity()
f.hit(27.5, f.a, 12)

f = fixture()
f.hit(4, f.a, 12)
f.equip(f.spear)
f.hit(4.2, f.a, 0)
f.hit(4.4, f.a, 0)
f.hit(4.6, f.a, 3)
f.equip(f.lighter)
f.lighter.empty = true
f.hit(4.8, f.b, 0, "kill")
f.lighter.empty = false
f.hit(5, f.b, 0)
f.equip(f.plain)
f.hit(8.9, f.a, 0)
f.equip(f.lighter)
f.hit(9, f.a, 0)
-- The targeting source changed from alive to removed without a drop event.
f.aggro(f.b, true)
now = 15
f.b.alive = false
assert(not Aggro.IsQuiet(f.player, now, 4))
f.hit(19, f.a, 12)

print("meteor refinement combat checks passed")
