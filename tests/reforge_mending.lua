package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local Mending = require("randomforge/equipment/reforge_mending")
local Durability = require("randomforge/equipment/durability")
local Rules = require("randomforge/equipment/quality_rules")

local now = 30
function GetTime()
    return now
end

local function entity(tags, combat)
    local inst = { components = {}, listeners = {}, tags = tags or {}, tasks = {}, valid = true }
    function inst:IsValid()
        return self.valid
    end
    function inst:HasTag(tag)
        return self.tags[tag] == true
    end
    function inst:ListenForEvent(event, callback, source)
        source = source or self
        source.listeners[event] = source.listeners[event] or {}
        source.listeners[event][callback] = self
    end
    function inst:RemoveEventCallback(event, callback, source)
        source = source or self
        if source.listeners[event] ~= nil then
            source.listeners[event][callback] = nil
        end
    end
    function inst:PushEvent(event, data)
        local callbacks = {}
        for callback in pairs(self.listeners[event] or {}) do
            callbacks[#callbacks + 1] = callback
        end
        for _, callback in ipairs(callbacks) do
            callback(self, data)
        end
    end
    function inst:DoTaskInTime(delay, callback)
        local task = { due = now + delay, callback = callback, item = self, cancelled = false }
        function task:Cancel()
            self.cancelled = true
        end
        function task:Run()
            if not self.cancelled then
                self.callback(self.item)
            end
        end
        self.tasks[#self.tasks + 1] = task
        return task
    end
    inst.components.combat = combat
    return inst
end

local function event_count(inst, event)
    local count = 0
    for _ in pairs(inst.listeners[event] or {}) do
        count = count + 1
    end
    return count
end

local function player(last_active)
    return entity({ player = true }, {
        laststartattacktime = 0,
        lastdoattacktime = 0,
        lastwasattackedtime = last_active or 0,
    })
end

local function sample(prefab, kind, owner)
    local item = entity()
    item.prefab = prefab
    local component = { percent = 0.5, reads = 0 }
    function component:GetPercent()
        self.reads = self.reads + 1
        return self.percent
    end
    function component:SetPercent(percent)
        self.percent = percent
        item:PushEvent(kind == "perishable" and "perishchange" or "percentusedchange")
    end
    if kind == "finiteuses" then
        component.total = 100
        function component:SetMaxUses(value)
            self.total = value
        end
        function component:SetUses(value)
            self.percent = value / self.total
            item:PushEvent("percentusedchange")
        end
    elseif kind == "armor" then
        component.maxcondition = 100
        function component:SetCondition(value)
            self.percent = value / self.maxcondition
            item:PushEvent("perishchange")
        end
    end
    item.components[kind] = component
    item.components.inventoryitem = {
        GetGrandOwner = function()
            return owner
        end,
    }
    return { inst = item }, component, item
end

local owner = player(now)
local clock, fuel, clock_item = sample("pocketwatch_weapon", "fueled", owner)
Mending.Apply(clock, false)
assert(clock._reforge_mending == nil)
Mending.Apply(clock, true)
Mending.Apply(clock, true)
local timer = clock._reforge_mending
assert(event_count(clock_item, "percentusedchange") == 1)
local function tick(at, expected)
    local task = timer.task
    assert(task ~= nil and task.due == at and not task.cancelled)
    now = at
    task:Run()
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
Mending.Remove(clock)
assert(clock._reforge_mending == nil and event_count(clock_item, "percentusedchange") == 0)

local box_owner = entity()
local ownerless, ownerless_fuel, ownerless_item = sample("pocketwatch_weapon", "fueled", nil)
Mending.Apply(ownerless, true)
assert(ownerless._reforge_mending.task == nil)
assert(#ownerless_item.tasks == 0)
local bag_owner
ownerless_item.components.inventoryitem.GetGrandOwner = function()
    return bag_owner
end
bag_owner = box_owner
ownerless_item:PushEvent("onputininventory", box_owner)
assert(ownerless._reforge_mending.task == nil)
bag_owner = owner
ownerless_item:PushEvent("onownerputininventory", owner)
local pickup_task = ownerless._reforge_mending.task
assert(pickup_task ~= nil and pickup_task.due == now + Mending.interval)
bag_owner = nil
ownerless_item:PushEvent("onownerdropped")
assert(pickup_task.cancelled and ownerless._reforge_mending.task == nil)
bag_owner = owner
ownerless_item:PushEvent("onputininventory", owner)
local dropped_task = ownerless._reforge_mending.task
assert(dropped_task ~= nil)
bag_owner = nil
ownerless_item:PushEvent("ondropped")
assert(dropped_task.cancelled and ownerless._reforge_mending.task == nil)
assert(ownerless_fuel:GetPercent() == 0.5)

local owner_a = player(now)
local owner_b = player(now)
local moved, _, moved_item = sample("pocketwatch_weapon", "fueled", owner_a)
Mending.Apply(moved, true)
local old_task = moved._reforge_mending.task
local old_listener = moved._reforge_mending.on_owner_state
assert(old_task ~= nil and event_count(owner_a, "ms_respawnedfromghost") == 1)
assert(
    owner_a.listeners.ms_respawnedfromghost[old_listener] == moved_item,
    "the item owns its resuscitation subscription"
)
assert(owner_a.listeners.ms_becameghost[old_listener] == moved_item, "the item owns its ghost subscription")
moved_item.components.inventoryitem.GetGrandOwner = function()
    return owner_b
end
moved_item:PushEvent("onputininventory", owner_b)
assert(moved._reforge_mending.owner == owner_b and not old_task.cancelled)
owner_a:PushEvent("ms_becameghost")
assert(not old_task.cancelled)
owner_b.tags.playerghost = true
owner_b:PushEvent("ms_becameghost")
assert(old_task.cancelled and moved._reforge_mending.task == nil)
owner_b.tags.playerghost = nil
owner_b:PushEvent("ms_respawnedfromghost")
local resumed_task = moved._reforge_mending.task
assert(resumed_task ~= nil and resumed_task.due == now + Mending.interval)
assert(old_listener == moved._reforge_mending.on_owner_state)
moved_item.components.inventoryitem.GetGrandOwner = function()
    return nil
end
moved_item:PushEvent("ondropped")
assert(resumed_task.cancelled and event_count(owner_b, "ms_respawnedfromghost") == 0)
Mending.Remove(moved)
assert(event_count(owner_b, "ms_respawnedfromghost") == 0)

local replaced, old_component, replaced_item = sample("hambat", "perishable", owner)
Mending.Apply(replaced, true)
local reads = old_component.reads
old_component.GetPercent = function()
    error("detached perishable was read")
end
replaced_item.components.perishable = {
    GetPercent = function()
        return 0.5
    end,
}
replaced_item:PushEvent("perishchange")
assert(old_component.reads == reads and replaced._reforge_mending.task == nil)
Mending.Apply(replaced, true)
assert(replaced._reforge_mending.component == replaced_item.components.perishable)
assert(event_count(replaced_item, "perishchange") == 1)
Mending.Remove(replaced)

local bat = sample("hambat", "perishable", owner)
Mending.Apply(bat, true)
assert(bat._reforge_mending.event == "perishchange")
local bugzapper = sample("bugzapper", "fueled", owner)
Mending.Apply(bugzapper, true)
assert(bugzapper._reforge_mending == nil)

local integrated, uses, integrated_item = sample("spear", "finiteuses", owner)
local record = Rules.NewRecord(2, 0, "spear")
for _ = 1, Durability.max_reforges do
    Durability.AdvanceReforge(record, "spear")
end
integrated.record = record
assert(Durability.Apply(integrated) and integrated._reforge_mending ~= nil)
Durability.Apply(integrated)
assert(event_count(integrated_item, "percentusedchange") == 1)
local integrated_task = integrated._reforge_mending.task
assert(integrated_task ~= nil)
Durability.Remove(integrated)
assert(integrated_task.cancelled and integrated._reforge_mending == nil)
assert(event_count(integrated_item, "percentusedchange") == 0)
assert(uses.total == 100)

local special_resources = {
    { prefab = "hambat", kind = "perishable", event = "perishchange" },
    { prefab = "nightstick", kind = "fueled", event = "percentusedchange" },
    { prefab = "lighter", kind = "fueled", event = "percentusedchange" },
    { prefab = "pocketwatch_weapon", kind = "fueled", event = "percentusedchange" },
}
for _, special in ipairs(special_resources) do
    for count = Durability.max_reforges - 1, Durability.max_reforges do
        local resource, _, resource_item = sample(special.prefab, special.kind, owner)
        local resource_record = Rules.NewRecord(2, 0, special.prefab)
        for _ = 1, count do
            Durability.AdvanceReforge(resource_record, special.prefab)
        end
        resource.record = resource_record
        assert(resource_item.components.armor == nil and resource_item.components.finiteuses == nil)
        Durability.Apply(resource)
        if count == Durability.max_reforges then
            local mending = assert(resource._reforge_mending, special.prefab .. " must attach at ten reforges")
            assert(mending.kind == special.kind and mending.event == special.event)
            assert(mending.task ~= nil, special.prefab .. " should schedule its first recovery")
            local task = mending.task
            Durability.Remove(resource)
            assert(task.cancelled and resource._reforge_mending == nil)
        else
            assert(resource._reforge_mending == nil, special.prefab .. " must not attach at nine reforges")
            assert(#resource_item.tasks == 0)
        end
    end
end

local missing_component_item = entity()
missing_component_item.prefab = "spear"
missing_component_item.components.inventoryitem = {
    GetGrandOwner = function()
        return owner
    end,
}
local missing_component_record = Rules.NewRecord(2, 0, "spear")
for _ = 1, Durability.max_reforges do
    Durability.AdvanceReforge(missing_component_record, "spear")
end
local missing_component = { inst = missing_component_item, record = missing_component_record }
Durability.Apply(missing_component)
assert(missing_component._reforge_mending == nil and #missing_component_item.tasks == 0)

print("Reforge out-of-combat mending, ownership, and lifecycle passed.")
