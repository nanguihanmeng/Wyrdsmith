package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local Mending = require("randomforge/equipment/reforge_mending")

local now = 30
function GetTime()
    return now
end

local owner = {
    IsValid = function()
        return true
    end,
    HasTag = function(_, tag)
        return tag == "player"
    end,
    components = { combat = { lastwasattackedtime = now } },
}
local function sample(prefab, kind)
    local events = {}
    local component = { percent = 0.5 }
    local item = {
        prefab = prefab,
        components = {
            [kind] = component,
            inventoryitem = {
                GetGrandOwner = function()
                    return owner
                end,
            },
        },
        IsValid = function()
            return true
        end,
        ListenForEvent = function(_, event, fn)
            events[event] = fn
        end,
        RemoveEventCallback = function(_, event, fn)
            assert(events[event] == fn)
            events[event] = nil
        end,
        DoTaskInTime = function(_, delay, callback)
            return {
                due = now + delay,
                run = callback,
                Cancel = function(task)
                    task.cancelled = true
                end,
            }
        end,
    }
    function component:GetPercent()
        return self.percent
    end
    function component:SetPercent(percent)
        self.percent = percent
        local event = kind == "perishable" and "perishchange" or "percentusedchange"
        if events[event] ~= nil then
            events[event]()
        end
    end
    return { inst = item }, component
end

local clock, fuel = sample("pocketwatch_weapon", "fueled")
Mending.Apply(clock, false)
assert(clock._reforge_mending == nil)
Mending.Apply(clock, true)
local timer = clock._reforge_mending
local function tick(at, expected)
    local task = timer.task
    assert(task.due == at and not task.cancelled)
    now = at
    task.run(clock.inst)
    assert(math.abs(fuel:GetPercent() - expected) < 0.00001)
end
tick(32, 0.5)
owner.components.combat.lastdoattacktime = now
tick(35, 0.5)
tick(37, 0.51)
tick(39, 0.52)
fuel:SetPercent(0.995)
tick(41, 1)
assert(timer.task == nil)
fuel:SetPercent(0)
assert(timer.task == nil)
Mending.Remove(clock)
assert(clock._reforge_mending == nil)

local bat = sample("hambat", "perishable")
Mending.Apply(bat, true)
assert(bat._reforge_mending.event == "perishchange")
local bugzapper = sample("bugzapper", "fueled")
Mending.Apply(bugzapper, true)
assert(bugzapper._reforge_mending == nil)
