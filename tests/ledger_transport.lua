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

local function copy(value)
    if type(value) ~= "table" then
        return value
    end
    local duplicate = {}
    for key, entry in pairs(value) do
        duplicate[key] = copy(entry)
    end
    return duplicate
end
package.loaded.json.encode = function(value)
    encoded[#encoded + 1] = copy(value)
    return tostring(#encoded)
end

Class = function(init)
    local methods = {}
    return setmetatable(methods, {
        __call = function(_, inst)
            local instance = setmetatable({}, { __index = methods })
            init(instance, inst)
            return instance
        end,
    })
end
local Ledger = require("components/rf_forge_ledger")
local Recovery = require("randomforge/history/ledger_recovery")
local shards, queue, traffic = {}, {}, {}
local silent_updates = {}
TheShard = {
    GetShardId = function()
        return TheWorld.ismastershard and "1" or "2"
    end,
}
Shard_IsWorldAvailable = function()
    return true
end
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
    SendModRPCToClient = function(name, user, day, _, epoch, show_notice)
        assert(name == "notice" and user == "KU_cave")
        local log = show_notice == false and silent_updates or notices
        log[#log + 1] = { day = day, epoch = epoch }
    end,
    SendModRPCToShard = function(name, destination, ...)
        queue[#queue + 1] = {
            source = TheShard:GetShardId(),
            destination = destination,
            name = name,
            args = { ... },
        }
    end,
}, { items = {}, by_prefab = {} })

local function load_shard(id, saved)
    local inst = {
        ismastersim = true,
        ismastershard = id == "1",
        state = { cycles = 0, time = 0.347326432328742 },
        components = {},
        tasks = {},
        AddComponent = function(self)
            self.components.rf_forge_ledger = Ledger(self)
        end,
        WatchWorldState = function(self, _, callback)
            self.refresh = callback
        end,
        DoTaskInTime = function(self, _, callback)
            self.tasks[#self.tasks + 1] = callback
            return callback
        end,
        DoPeriodicTask = function(self, _, callback)
            self.heartbeat = callback
        end,
    }
    shards[id], TheWorld = inst, inst
    world_post_init(inst)
    local state = inst.components.rf_forge_ledger
    state:OnLoad(copy(saved))
    return state
end

local function run(id, callback)
    TheWorld = shards[id]
    callback(TheWorld)
end

local function drain()
    local budget = 100
    while #queue > 0 or #shards["1"].tasks > 0 or #shards["2"].tasks > 0 do
        assert(budget > 0, "shards must settle")
        budget = budget - 1
        for id, inst in pairs(shards) do
            local tasks = inst.tasks
            inst.tasks = {}
            for _, task in ipairs(tasks) do
                run(id, task)
            end
        end
        local packet = table.remove(queue, 1)
        if packet then
            traffic[#traffic + 1] = packet
            run(packet.destination, function()
                handlers[packet.name](packet.source, unpack(packet.args))
            end)
        end
    end
end

local function forge(state, prefab, quality, day)
    local item = {
        prefab = prefab,
        components = {
            rf_identity = {
                record = { quality = quality, strength = 7 },
                IsQuarantined = function()
                    return false
                end,
            },
            rf_history = { record = { complete = true, forger = "Smith", day = day or 1 } },
        },
    }
    TheWorld = state.inst
    assert(state:Record(item, false))
    return item
end

local function heartbeat()
    traffic = {}
    run("2", function(inst)
        inst.heartbeat()
    end)
    drain()
end

local earth = load_shard("1")
local caves = load_shard("2")
notices = {}
drain()
forge(caves, "spear", 6)
forge(caves, "armorwood", 7)
drain()
assert(next(caves.outbox) == nil)
heartbeat()
assert(#traffic == 1 and traffic[1].name == "sync", "healthy sync only sends the summary")

local earlier_earth = copy(earth:OnSave())
local spear = forge(caves, "spear", 7)
drain()
assert(next(caves.outbox) == nil and caves:Status(spear) == "pending")
assert(caves.recovery_pool.spear["7:7"][1].id == spear.components.rf_identity.record.ledger_id)
local later_caves = copy(caves:OnSave())

-- Another ground submission leaves the day and revision equal while the cave score is missing.
earth = load_shard("1", earlier_earth)
forge(earth, "armorwood", 8)
assert(earth.candidate_revision == caves.candidate_revision and earth.published_day == caves.published_day)
queue = {}
earth = load_shard("1", earth:OnSave())
caves = load_shard("2", later_caves)
assert(next(caves.outbox) == nil and earth:Status(spear) == "outside")
traffic = {}
drain()
assert(caves:Status(spear) == "pending" and earth:Status(spear) == "pending")
assert(
    caves.candidates.armorwood[1].id == earth.candidates.armorwood[1].id,
    "the mirror refreshes even when revisions matched"
)
assert(earth.published.spear == nil and #notices == 0)
local replay
for _, packet in ipairs(traffic) do
    if packet.name == "submit" then
        assert(replay == nil and packet.args[1] == "spear" and packet.args[2] == "7:7" and packet.args[4] == false)
        replay = packet
    end
end
assert(replay, "only the missing group is replayed even when day and revision matched")

for _ = 1, 2 do
    queue[#queue + 1] = replay
    drain()
end
assert(#earth.candidates.spear == 2 and #notices == 0)
run("1", function(inst)
    inst.state.cycles = 7
    inst.refresh()
end)
drain()
assert(earth.published_day == 8 and caves.published_day == 8)
assert(caves:Status(spear) == 1 and #earth.published.spear == 2)
assert(earth.published.spear[1].id == spear.components.rf_identity.record.ledger_id)
assert(earth.published.spear[2].id ~= earth.published.spear[1].id and #notices == 2)

queue[#queue + 1] = replay
drain()
assert(earth.submitted.spear == nil and #notices == 2, "replaying a published row remains quiet")

earth = load_shard("1", earth:OnSave())
caves = load_shard("2", caves:OnSave())
shards["1"].state.cycles, shards["2"].state.cycles = 7, 7
drain()
heartbeat()
assert(#traffic == 1 and traffic[1].name == "sync")
assert(Recovery.Summary(earth:SourceCheckpoint("2")) == Recovery.Summary(caves.recovery))

local recent = forge(caves, "spear", 7, 2)
drain()
heartbeat()
assert(
    caves:Status(recent) == "pending" and #traffic == 1 and traffic[1].name == "sync",
    "a normal addition advances the checkpoint with the delta"
)
for day = 3, 14 do
    forge(caves, "spear", 7, day)
end
assert(#caves.recovery_pool.spear["7:7"] == 10, "the cave keeps only the best ten per group")
drain()
heartbeat()
assert(#traffic == 1 and traffic[1].name == "sync")
forge(caves, "spear", 7, 1)
drain()
heartbeat()
assert(#traffic == 1 and traffic[1].name == "sync", "a full group still advances the checkpoint with only the new row")

local old_save = copy(later_caves)
old_save.recovery_pool = nil
caves = load_shard("2", old_save)
assert(
    caves.recovery_pool.spear["7:7"][1].id == spear.components.rf_identity.record.ledger_id,
    "a legacy save can recover a locally authored row from its saved candidate mirror"
)

earth = load_shard("1")
caves = load_shard("2")
drain()
local before_forging = copy(caves:OnSave())
local old_spear = forge(caves, "spear", 7, 9)
drain()
caves = load_shard("2", before_forging)
drain()
local new_spear = forge(caves, "spear", 7, 1)
drain()
assert(caves.serial == 1, "the old cave save reuses its counter")
assert(old_spear.components.rf_identity.record.ledger_id ~= new_spear.components.rf_identity.record.ledger_id)
assert(#earth.candidates.spear == 2 and earth:Status(new_spear) == "pending", "both cave runs have distinct records")

earth = load_shard("1")
caves = load_shard("2")
drain()
earlier_earth = copy(earth:OnSave())
local acknowledged = forge(caves, "spear", 7, 1)
drain()
assert(next(caves.outbox) == nil)
local unsent = forge(caves, "spear", 7, 2)
earth = load_shard("1", earlier_earth)
caves = load_shard("2", caves:OnSave())
drain()
assert(
    earth:Status(unsent) == "pending" and earth:Status(acknowledged) == "pending",
    "an unacknowledged delta from the later save cannot conceal another missing row"
)

earth = load_shard("1")
caves = load_shard("2")
drain()
earlier_earth = copy(earth:OnSave())
local first = forge(caves, "spear", 7, 1)
run("2", table.remove(shards["2"].tasks, 1))
local second = forge(caves, "spear", 7, 2)
run("2", table.remove(shards["2"].tasks, 1))
local first_submit, second_submit = queue[1], queue[2]
assert(first_submit.name == "submit" and second_submit.name == "submit")
queue = {}
run("1", function()
    handlers.submit("2", unpack(first_submit.args))
end)
drain()
assert(caves.outbox.spear["7:7"][1].id == second.components.rf_identity.record.ledger_id)
earth = load_shard("1", earlier_earth)
drain()
heartbeat()
assert(
    earth:Status(first) == "pending" and earth:Status(second) == "pending",
    "a partial receipt followed by a disconnect cannot conceal an acknowledged row"
)

earth = load_shard("1")
caves = load_shard("2")
drain()
forge(caves, "spear", 7, 1)
run("2", table.remove(shards["2"].tasks, 1))
local pending_a = table.remove(queue, 1)
run("1", function()
    handlers.submit("2", unpack(pending_a.args))
end)
forge(caves, "spear", 7, 2)
run("2", table.remove(shards["2"].tasks, 1))
while queue[1].name ~= "submit" do
    local reply = table.remove(queue, 1)
    run("2", function()
        handlers[reply.name]("1", unpack(reply.args))
    end)
end
forge(caves, "spear", 7, 3)
run("2", table.remove(shards["2"].tasks, 1))
drain()
heartbeat()
assert(
    #earth.candidates.spear == 3 and #traffic == 1 and traffic[1].name == "sync",
    "a partial receipt still allows consecutive in-flight deltas to advance the checkpoint"
)

earth = load_shard("1")
caves = load_shard("2")
drain()
earlier_earth = copy(earth:OnSave())
local prior_spear = forge(earth, "spear", 7)
drain()
traffic = {}
run("1", function(inst)
    inst.state.cycles = 7
    inst.refresh()
end)
drain()
local old_publication, old_run = traffic, caves.synced_run
assert(caves.published.spear[1].quality == 7)
local kept_caves = copy(caves:OnSave())
earth = load_shard("1", earlier_earth)
local replacement = forge(earth, "spear", 8)
run("1", function(inst)
    inst.state.cycles = 7
    inst.refresh()
end)
queue = {} -- The cave was offline for the new publication.
caves = load_shard("2", kept_caves)
assert(earth.published_day == caves.published_day and earth.candidate_revision == caves.candidate_revision)
drain()
assert(caves.published.spear[1].quality == 8 and caves.synced_run == earth.run_key)
assert(earth.run_key ~= old_run and earth.serial == 1)
assert(caves:Status(prior_spear) == "outside" and caves:Status(replacement) == 1)
assert(silent_updates[#silent_updates].day == 8 and silent_updates[#silent_updates].epoch == caves.view_epoch)
for _, packet in ipairs(old_publication) do
    queue[#queue + 1] = packet
end
drain()
assert(caves.published.spear[1].quality == 8, "an older ground instance cannot restore a retired publication")
heartbeat()
assert(#traffic == 1 and traffic[1].name == "sync", "a restored cave resumes normal summary-only synchronization")

local day_eight = copy(earth:OnSave())
run("1", function(inst)
    inst.state.cycles = 14
    inst.refresh()
end)
drain()
assert(caves.noticed_day == 15)
earth = load_shard("1", day_eight)
shards["1"].state.cycles = 7
drain()
heartbeat()
assert(caves.published_day == 8 and caves.noticed_day == 15)
local reset = silent_updates[#silent_updates]
assert(reset.day == 8 and reset.epoch == caves.view_epoch)
run("1", function(inst)
    inst.state.cycles = 14
    inst.refresh()
end)
drain()
local updated = silent_updates[#silent_updates]
assert(updated.day == 15 and updated.epoch == reset.epoch, "revisiting a publication still updates the cave clients")
