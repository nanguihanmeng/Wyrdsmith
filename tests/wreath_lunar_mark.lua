package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local Mark = require("randomforge/equipment/wreath_lunar_mark")
local Rules = require("randomforge/equipment/wreath_rules")

local function actor(tag)
    return {
        components = {},
        IsValid = function()
            return true
        end,
        HasTag = function(_, name)
            return name == tag
        end,
    }
end

local player = actor("player")
local pet = actor()
pet.components.follower = {
    GetLeader = function()
        return player
    end,
}
local monster = actor("monster")
local another_player = actor("player")
local combat = { modifiers = {} }
combat.externaldamagetakenmultipliers = {
    SetModifier = function(_, source, value)
        combat.modifiers[source] = value
    end,
    RemoveModifier = function(_, source)
        combat.modifiers[source] = nil
    end,
}
function combat:GetAttacked_Internal(_, damage, _, _, special)
    -- Model the native regular-damage stage separately from planar damage.
    for _, multiplier in pairs(self.modifiers) do
        damage = damage * multiplier
    end
    return damage, special
end
local original = combat.GetAttacked_Internal
local target = actor()
target.components.combat = combat
target.components.health = {
    IsDead = function()
        return false
    end,
}
function target:GetDebuff()
    return self.mark
end
function target:RemoveDebuff()
    local mark = self.mark
    if mark then
        self.mark = nil
        mark.detached()
    end
end
function target:AddDebuff(_, _, data)
    if self.mark then
        self.mark.extended()
        return
    end
    local mark = { components = {}, tasks = {} }
    local debuff = {}
    function debuff:SetAttachedFn(fn)
        mark.attached = fn
    end
    function debuff:SetExtendedFn(fn)
        mark.extended = fn
    end
    function debuff:SetDetachedFn(fn)
        mark.detached = fn
    end
    function debuff:Stop()
        target:RemoveDebuff()
    end
    mark.components.debuff = debuff
    function mark:DoTaskInTime(delay, fn)
        assert(delay == 0 or delay == Rules.lunar_mark_duration)
        local task = {
            delay = delay,
            fn = fn,
            Cancel = function(t)
                t.cancelled = true
            end,
        }
        self.tasks[#self.tasks + 1] = task
        return task
    end
    function mark:ListenForEvent() end
    function mark:Remove() end
    Mark.Install(mark)
    self.mark = mark
    mark.attached(mark, self, nil, nil, data)
end

local function hit(rank)
    Mark.Apply({ target = target, damageresolved = 1 }, Rules.bonuses[rank])
end
Mark.Apply({ target = target, damageresolved = 0 }, Rules.bonuses[8])
assert(target.mark == nil)
hit(7)
local mark = target.mark
assert(combat.modifiers[mark] == 1.075)
local special = { planar = 3, other = 2 }
local damage, result = combat:GetAttacked_Internal(player, 10, nil, nil, special)
assert(damage == 10 * 1.075 and result.planar == 6.5 and result.other == 2 and special.planar == 3)
_, result = combat:GetAttacked_Internal(pet, 10)
assert(result.planar == 3.5)
_, result = combat:GetAttacked_Internal(another_player, 10)
assert(result.planar == 3.5)
damage, result = combat:GetAttacked_Internal(monster, 10, nil, nil, special)
assert(damage == 10 * 1.075 and result == special)
local timer = mark._rf_lunar_task
hit(6)
assert(target.mark == mark and mark._rf_lunar_task == timer)
hit(7)
assert(timer.cancelled and mark._rf_lunar_task ~= timer)
hit(8)
assert(target.mark ~= mark and combat.modifiers[mark] == nil)
mark = target.mark
assert(combat.modifiers[mark] == 1.15)
mark._rf_lunar_task.fn()
assert(target.mark == nil and combat.GetAttacked_Internal == original and next(combat.modifiers) == nil)

target:AddDebuff(nil, nil, nil)
local restored = assert(target.mark)
assert(restored.tasks[1].delay == 0 and combat.GetAttacked_Internal == original and next(combat.modifiers) == nil)
restored.tasks[1].fn()
assert(target.mark == nil)

target:AddDebuff(nil, nil, nil)
restored = assert(target.mark)
hit(7)
assert(target.mark ~= restored and combat.modifiers[target.mark] == 1.075)
print("Wreath lunar mark passed.")
