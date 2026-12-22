package.path = "wyrdsmith/scripts/?.lua;" .. package.path
package.loaded.json = {
    encode = function()
        return "{}"
    end,
    decode = function()
        return {}
    end,
}

local Client = require("randomforge/presentation/ledger_client")
local Transport = require("randomforge/history/ledger_transport")
local clock, tasks, dispatched = 0, {}, 0
GetTime = function()
    return clock
end
TheNet = {
    IsDedicated = function()
        return false
    end,
}
ThePlayer = { userid = "KU_test" }
local player = ThePlayer
local state = {
    published_day = 0,
    Status = function(_, item)
        return item.status
    end,
}
TheWorld = { ismastersim = true, components = { rf_forge_ledger = state } }
Ents = {}

Transport.Install({
    AddShardModRPCHandler = function() end,
    AddPrefabPostInit = function() end,
    AddModRPCHandler = function() end,
    AddClientModRPCHandler = function() end,
    GetModRPC = function(_, name)
        return name
    end,
    SendModRPCToServer = function(verb)
        assert(verb == "rank")
        dispatched = dispatched + 1
    end,
}, { items = {}, by_prefab = { spear = true } })

local function advance(time)
    clock = time
    for _, task in ipairs(tasks) do
        if not task.cancelled and task.due <= time then
            task.cancelled = true
            task.run()
        end
    end
end

local function equip_slot(id, status)
    local listeners = {}
    local item = {
        GUID = id,
        prefab = "spear",
        status = status,
        components = {
            inventoryitem = {
                GetGrandOwner = function()
                    return player
                end,
            },
        },
        IsValid = function()
            return true
        end,
        PushEvent = function(_, name)
            listeners[name]()
        end,
    }
    Ents[id] = item
    local tile = {
        item = item,
        OnLoseFocus = function() end,
        inst = {
            ListenForEvent = function(_, name, callback)
                listeners[name] = callback
            end,
            DoTaskInTime = function(_, delay, callback)
                local task = {
                    due = clock + delay,
                    run = callback,
                    Cancel = function(self)
                        self.cancelled = true
                    end,
                }
                tasks[#tasks + 1] = task
                return task
            end,
        },
        UpdateTooltip = function(self)
            self.tooltip = Client.RankLine(self.item)
        end,
    }
    Client.InstallTile(tile)
    return tile
end

local function hover(tile)
    tile.focus = true
    tile:OnGainFocus()
end

local function leave(tile)
    tile.focus = false
    tile:OnLoseFocus()
end

local first, second, third = equip_slot(1, 1), equip_slot(2, "pending"), equip_slot(3, 3)
hover(first)
assert(first.tooltip:find("1", 1, true))
advance(0.1)
leave(first)
hover(second)
assert(Client.RankLine(second.item) == nil, "server rate limit dropped the rapid hover")
advance(0.5)
assert(second.tooltip == Client.RankLine(second.item) and second.tooltip, "focused tile retries and receives its rank")
local pending = second.tooltip

advance(0.55)
leave(second)
hover(third)
leave(third)
advance(0.95)
assert(Client.RankLine(third.item) == nil, "losing focus cancels the retry")
hover(second)
assert(Client.RankLine(second.item) == pending, "a received rank can be reused")

state.published_day, second.item.status = 8, 2
Client.Receive("updates", 8, "{}")
assert(second.tooltip:find("2", 1, true), "publication refreshes the currently focused item")
advance(1.0)
state.published_day, second.item.status = 15, 1
Client.Receive("updates", 15, "{}")
assert(second.tooltip == nil, "old visible results are cleared at publication")
Client.Receive("rank", second.item, 2, 8)
assert(second.tooltip == nil, "an in-flight answer for the previous publication cannot refill the cache")
advance(1.4)
assert(second.tooltip:find("1", 1, true), "a throttled publication refresh retries")
Client.Receive("updates", 15, "{}")
assert(second.tooltip:find("1", 1, true), "a repeated notice keeps a current rank")
leave(second)
hover(first)
assert(Client.RankLine(first.item) == nil, "other cached items are re-queried on next hover")
leave(first)

TheWorld = { ismastersim = false }
hover(third)
advance(2)
assert(dispatched == 2, "an unanswered remote request receives one retry")
advance(3)
assert(dispatched == 2, "a missing reply cannot start a polling loop")
leave(third)
hover(third)
assert(dispatched == 3, "an unanswered request does not start the five-second cache")
Client.Receive("rank", third.item, 3)
advance(4)
assert(dispatched == 3 and third.tooltip:find("3", 1, true), "an older server's reply still works and cancels retry")
leave(third)
hover(first)
TheWorld = { ismastersim = false }
advance(4.5)
assert(dispatched == 4 and Client.RankLine(third.item) == nil, "world changes stop old retries and hide old ranks")

TheWorld = { ismastersim = true, components = { rf_forge_ledger = state } }
local rolled = equip_slot(4, 1)
state.published_day, state.view_epoch = 15, 0
Client.Receive("updates", 15, "{}", 0)
advance(5)
hover(rolled)
assert(rolled.tooltip:find("1", 1, true))
state.published_day, state.view_epoch, rolled.item.status = 8, 1, 3
assert(Client.Receive("updates", 8, "{}", 1), "a new ground context can go back to an earlier day")
assert(rolled.tooltip == nil, "the old tooltip clears during rollback synchronization")
assert(not Client.Receive("updates", 15, "{}", 0), "a late pre-rollback notice is ignored")
Client.Receive("rank", rolled.item, 1, 15, 0)
assert(rolled.tooltip == nil, "a late pre-rollback rank cannot refill the cache")
advance(5.5)
assert(rolled.tooltip:find("3", 1, true), "the current item receives its recovered rank")

state.view_epoch, rolled.item.status = 2, 2
advance(11)
Client.Focus(rolled.item)
assert(rolled.tooltip:find("2", 1, true), "a new rank context is also discovered without a prior notice")
Client.Receive("rank", rolled.item, 3, 8, 1)
assert(rolled.tooltip:find("2", 1, true), "an old epoch is ignored even at the same publication day")

leave(rolled)
TheWorld = { ismastersim = false }
local before = dispatched
assert(Client.ControllerRankLine(first.item, true) == nil)
Client.ControllerRankLine(first.item, false)
assert(dispatched == before + 1, "controller frames share the same request")
advance(12)
Client.ControllerRankLine(first.item, false)
advance(18)
Client.ControllerRankLine(first.item, false)
assert(dispatched == before + 2, "a held cursor only retries once")
Client.Receive("rank", first.item, 1)
assert(Client.ControllerRankLine(first.item, false):find("1", 1, true))
print("RF_LEDGER_HOVER_PASS")
