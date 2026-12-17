package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local packets, notices, handlers, encoded = {}, {}, {}, {}
package.loaded.json = {
    encode = function(value)
        encoded[#encoded + 1] = value
        return tostring(#encoded)
    end,
    decode = function(payload)
        return encoded[tonumber(payload)]
    end,
}
TheNet = {
    IsDedicated = function()
        return true
    end,
}
SHARDID = { MASTER = "1" }
AllPlayers = { { userid = "KU_cave" } }
Shard_GetConnectedShards = function()
    return { ["2"] = true }
end

local function rpc(_, name)
    return name
end

local world_post_init
local Transport = require("randomforge/history/ledger_transport")
require("randomforge/history/ledger_book").Register({}, {})
Transport.Install({
    AddShardModRPCHandler = function(_, name, handler)
        handlers[name] = handler
    end,
    AddPrefabPostInit = function(_, handler)
        world_post_init = handler
    end,
    AddModRPCHandler = function() end,
    AddClientModRPCHandler = function() end,
    GetShardModRPC = rpc,
    GetClientModRPC = rpc,
    SendModRPCToShard = function(name, destination, ...)
        assert(destination == "2")
        packets[#packets + 1] = { name, ... }
    end,
    SendModRPCToClient = function(name, user, day)
        assert(name == "notice" and user == "KU_cave")
        notices[#notices + 1] = day
    end,
}, { items = {}, by_prefab = {} })

local Tables = require("randomforge/history/ledger_tables")
local row = assert(Tables.Row("2-0001", 7, 9, "Smith", 1, 1, 0.5))
local master = {
    inst = { ismastershard = true },
    published_day = 8,
    published = { spear = { row } },
    updates = { spear = true },
    candidates = {},
    candidate_revision = 0,
    curve = "same",
    Publish = function(self)
        return self.published_day
    end,
}
local function new_cave()
    return {
        inst = { ismastershard = false },
        published_day = 0,
        outbox = {},
        curve = master.curve,
        candidate_revision = 0,
    }
end
local function world(state)
    TheWorld = { ismastersim = true, components = { rf_forge_ledger = state } }
    return TheWorld
end
local function deliver(cave, skip)
    world(cave)
    for _, packet in ipairs(packets) do
        if packet[1] ~= skip then
            handlers[packet[1]]("1", unpack(packet, 2))
        end
    end
end
local function request(cave)
    packets = {}
    world(master)
    handlers.sync("2", cave.published_day, cave.synced_curve or "", cave.candidate_revision)
end

local cave = new_cave()
request(cave)
deliver(cave)
assert(
    cave.published_day == 8 and cave.noticed_day == 8 and #notices == 0,
    "initial snapshot silently seeds the notice day"
)

master.published_day = 15
request(cave)
deliver(cave, "board")
assert(cave.published_day == 8 and #notices == 0, "an incomplete snapshot cannot notify")
request(cave)
deliver(cave)
assert(cave.published.spear[1].id == row.id and cave.published_day == 15)
assert(cave.noticed_day == 15 and #notices == 1 and notices[1] == 15, "recovery delivers the missed notice")
deliver(cave)
handlers.notice("1", 15)
assert(#notices == 1, "replaying the snapshot or the original notice remains quiet")

local restarted = new_cave()
restarted.published_day, restarted.noticed_day, restarted.synced_curve = 15, 15, "same"
deliver(restarted)
assert(#notices == 1, "restored notice state prevents replay")

local refresh
local master_world = world(master)
master_world.AddComponent = function() end
master_world.WatchWorldState = function(_, _, callback)
    refresh = callback
end
master_world.DoTaskInTime = function() end
world_post_init(master_world)
master.published_day, packets, AllPlayers = 22, {}, {}
refresh()
AllPlayers = { { userid = "KU_cave" } }
local first_live = new_cave()
deliver(first_live, "notice")
assert(
    first_live.noticed_day == 22 and #notices == 2 and notices[2] == 22,
    "live publication uses the complete snapshot"
)
handlers.notice("1", 22)
assert(#notices == 2)
