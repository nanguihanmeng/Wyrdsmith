local json = require("json")
local Tables = require("randomforge/history/ledger_tables")
local Pool = require("randomforge/history/ledger_pool")
local Language = require("randomforge/language")

local M = {}
local namespace = "wyrdsmith_ledger"
local max_payload = 8192

local function decode(payload)
    if type(payload) == "string" and #payload <= max_payload then
        local ok, result = pcall(json.decode, payload)
        if ok and type(result) == "table" then
            return result
        end
    end
end

local function ledger()
    return TheWorld and TheWorld.ismastersim and TheWorld.components.rf_forge_ledger
end

local function owned(player, item)
    local inventoryitem = type(item) == "table"
        and Ents[item.GUID] == item
        and item:IsValid()
        and item.components.inventoryitem
    return player ~= nil and inventoryitem and inventoryitem:GetGrandOwner() == player
end

local function announce(day)
    if TheWorld == nil or day <= (TheWorld._rf_ledger_notice or 0) then
        return
    end
    TheWorld._rf_ledger_notice = day
    if Networking_Announcement and not TheNet:IsDedicated() then
        Networking_Announcement(
            Language.Text(
                "【现世神兵录】新榜已录。我为今日的锋芒落笔，也替明日的炉火留一页。",
                "[The Forge Ledger] A new ranking is written. I record the finest blades of today and leave a page for tomorrow's fires."
            ),
            nil,
            "default"
        )
    end
end

function M.Install(api, catalog)
    local target = SHARDID and tostring(SHARDID.MASTER) or "1"
    local client = not TheNet:IsDedicated() and require("randomforge/presentation/ledger_client") or nil
    local entries = {}
    for index, item in ipairs(catalog.items) do
        entries[index] = { item.prefab, item.kind }
    end
    local open_catalog = json.encode(entries)
    local function to_client(player, event, ...)
        if player == ThePlayer and client then
            if event == "notice" then
                local day = ...
                announce(day)
                client.Receive("updates", ...)
            else
                client.Receive(event, ...)
            end
        elseif player.userid ~= nil and player.userid ~= "" then
            api.SendModRPCToClient(api.GetClientModRPC(namespace, event), player.userid, ...)
        end
    end
    local function to_shard(shard, event, ...)
        api.SendModRPCToShard(api.GetShardModRPC(namespace, event), tostring(shard), ...)
    end
    local function notify(state)
        local changes = json.encode(state.updates)
        for _, player in ipairs(AllPlayers) do
            to_client(player, "notice", state.published_day, changes)
        end
    end
    local function notice_cave(state, day, should_notify)
        if Tables.ValidDay(day) and day > (state.noticed_day or 0) then
            state.noticed_day = day
            if should_notify then
                notify(state)
            end
        end
    end
    local function peers(fn)
        for shard in pairs(Shard_GetConnectedShards and Shard_GetConnectedShards() or {}) do
            fn(shard)
        end
    end
    local function send_board(state, destination, is_publication)
        local boards = {}
        for prefab in pairs(state.published) do
            boards[prefab] = true
        end
        for prefab in pairs(state.candidates) do
            boards[prefab] = true
        end
        local count = 0
        for _ in pairs(boards) do
            count = count + 1
        end
        to_shard(destination, "start", state.published_day, count, state.curve, state.candidate_revision)
        for prefab in pairs(boards) do
            to_shard(
                destination,
                "board",
                state.published_day,
                prefab,
                json.encode(state.published[prefab] or {}),
                state.updates[prefab] == true,
                json.encode(state.candidates[prefab] or {})
            )
        end
        to_shard(destination, "finish", state.published_day, is_publication)
    end

    local function sync_pending(state, prefab)
        state.candidate_revision = state.candidate_revision + 1
        local rows = json.encode(state.candidates[prefab] or {})
        peers(function(shard)
            to_shard(shard, "pending", state.published_day, state.candidate_revision, prefab, rows)
        end)
    end

    api.AddShardModRPCHandler(namespace, "submit", function(source, prefab, group, payload)
        local state = ledger()
        if not state or not state.inst.ismastershard or not Tables.ValidPrefab(prefab) or type(group) ~= "string" then
            return
        end
        local ids, changed = {}, false
        for _, row in ipairs(Tables.ReadRows(decode(payload))) do
            if Pool.Key(row) == group and row.id:sub(1, #tostring(source) + 1) == tostring(source) .. "-" then
                changed = state:Receive(prefab, row) or changed
                ids[row.id] = true
            end
        end
        if changed then
            sync_pending(state, prefab)
        end
        to_shard(source, "received", prefab, group, json.encode(ids), state.published_day, state.candidate_revision)
    end)
    api.AddShardModRPCHandler(namespace, "received", function(source, prefab, group, payload, day, revision)
        local state = ledger()
        local ids = decode(payload)
        if
            state
            and not state.inst.ismastershard
            and tostring(source) == target
            and Tables.ValidPrefab(prefab)
            and type(group) == "string"
            and ids
            and (day == 0 or Tables.ValidDay(day))
            and (revision == 0 or Tables.ValidDay(revision))
        then
            if
                state.synced_curve == state.curve
                and (state.published_day > day or state.published_day == day and state.candidate_revision >= revision)
            then
                state:Acknowledge(prefab, group, ids)
            else
                to_shard(target, "sync", state.published_day, state.synced_curve or "", state.candidate_revision)
            end
        end
    end)
    api.AddShardModRPCHandler(namespace, "sync", function(source, day, curve, revision)
        local state = ledger()
        if
            state
            and state.inst.ismastershard
            and (day ~= state.published_day or curve ~= state.curve or revision ~= state.candidate_revision)
        then
            send_board(state, source)
        end
    end)
    api.AddShardModRPCHandler(namespace, "pending", function(source, day, revision, prefab, payload)
        local state = ledger()
        if
            state
            and not state.inst.ismastershard
            and tostring(source) == target
            and day == state.published_day
            and state.synced_curve == state.curve
            and revision == state.candidate_revision + 1
            and Tables.ValidPrefab(prefab)
        then
            local rows = decode(payload)
            if rows then
                state.candidates[prefab] = Tables.ReadRows(rows)
                state.candidate_revision = revision
            end
        end
    end)
    api.AddShardModRPCHandler(namespace, "start", function(source, day, count, curve, revision)
        local state = ledger()
        if
            state
            and not state.inst.ismastershard
            and tostring(source) == target
            and (day == 0 or Tables.ValidDay(day))
            and type(count) == "number"
            and count >= 0
            and count % 1 == 0
            and curve == state.curve
            and (revision == 0 or Tables.ValidDay(revision))
        then
            state.ledger_sync = {
                day = day,
                count = count,
                received = 0,
                boards = {},
                updates = {},
                candidates = {},
                revision = revision,
                curve = curve,
            }
        end
    end)
    api.AddShardModRPCHandler(namespace, "board", function(source, day, prefab, payload, updated, candidates)
        local state = ledger()
        local sync = state and state.ledger_sync
        if
            sync
            and tostring(source) == target
            and sync.day == day
            and Tables.ValidPrefab(prefab)
            and sync.boards[prefab] == nil
            and sync.received < sync.count
        then
            local prior = decode(payload)
            local next_rows = decode(candidates)
            if prior and next_rows then
                sync.received = sync.received + 1
                sync.boards[prefab] = Tables.ReadRows(prior)
                if #next_rows > 0 then
                    sync.candidates[prefab] = Tables.ReadRows(next_rows)
                end
                if updated == true then
                    sync.updates[prefab] = true
                end
            end
        end
    end)
    api.AddShardModRPCHandler(namespace, "finish", function(source, day, is_publication)
        local state = ledger()
        local sync = state and state.ledger_sync
        if sync and tostring(source) == target and sync.day == day and sync.received == sync.count then
            local was_synced = state.synced_curve ~= nil or state.published_day > 0
            state.published_day, state.published, state.updates = day, sync.boards, sync.updates
            state.candidates, state.candidate_revision, state.synced_curve = sync.candidates, sync.revision, sync.curve
            state.ledger_sync = nil
            -- A first catch-up establishes the baseline. Later snapshots can deliver a missed notice.
            notice_cave(state, day, was_synced or is_publication == true)
            if state.flush and next(state.outbox) ~= nil then
                state.flush()
            end
        end
    end)
    api.AddShardModRPCHandler(namespace, "notice", function(source, day)
        local state = ledger()
        if state and not state.inst.ismastershard and tostring(source) == target and state.published_day == day then
            notice_cave(state, day, true)
        end
    end)

    api.AddPrefabPostInit("world", function(world)
        if not world.ismastersim then
            return
        end
        world:AddComponent("rf_forge_ledger")
        local state = world.components.rf_forge_ledger
        if state.inst.ismastershard then
            state.on_candidate = function(prefab)
                sync_pending(state, prefab)
            end
            local function refresh()
                local day = state:Publish()
                if day then
                    notify(state)
                    peers(function(shard)
                        send_board(state, shard, true)
                        to_shard(shard, "notice", day)
                    end)
                end
            end
            world:WatchWorldState("cycles", refresh)
            world:DoTaskInTime(0, refresh)
        else
            local function submit()
                for prefab, groups in pairs(state.outbox) do
                    for group, rows in pairs(groups) do
                        to_shard(target, "submit", prefab, group, json.encode(rows))
                    end
                end
            end
            local flush_task
            state.flush = function()
                if flush_task == nil and Shard_IsWorldAvailable(target) then
                    flush_task = world:DoTaskInTime(0, function()
                        flush_task = nil
                        if Shard_IsWorldAvailable(target) then
                            submit()
                        end
                    end)
                end
            end
            local function synchronize()
                if Shard_IsWorldAvailable(target) then
                    submit()
                    to_shard(target, "sync", state.published_day, state.synced_curve or "", state.candidate_revision)
                end
            end
            world:DoTaskInTime(0, synchronize)
            world:DoPeriodicTask(20, synchronize)
        end
    end)

    local function browse(player, book, request, prefab)
        local state = ledger()
        if
            not state
            or not owned(player, book)
            or book.prefab ~= "rf_forge_ledger"
            or not Tables.ValidDay(request)
            or not Tables.ValidPrefab(prefab)
            or catalog.by_prefab[prefab] == nil
        then
            return
        end
        to_client(
            player,
            "board",
            book,
            request,
            prefab,
            state.published_day,
            json.encode(Tables.View(state.published[Tables.Board(prefab)], player.userid))
        )
    end
    local function rank(player, item)
        local state = ledger()
        if not state or not owned(player, item) or not catalog.by_prefab[item.prefab] then
            return
        end
        local now = GetTime()
        if now - (player._rf_ledger_hover_time or -10) >= 0.2 then
            player._rf_ledger_hover_time = now
            local status = state:Status(item)
            to_client(player, "rank", item, status or "", state.published_day)
        end
    end
    api.AddModRPCHandler(namespace, "browse", browse)
    api.AddModRPCHandler(namespace, "rank", rank)
    for _, event in ipairs({ "open", "rank", "board" }) do
        api.AddClientModRPCHandler(namespace, event, function(...)
            if client then
                client.Receive(event, ...)
            end
        end)
    end
    api.AddClientModRPCHandler(namespace, "notice", function(day, changes)
        announce(day)
        if client then
            client.Receive("updates", day, changes)
        end
    end)
    if client then
        client.Install(catalog, function(event, ...)
            if ledger() then
                if event == "browse" then
                    browse(ThePlayer, ...)
                else
                    rank(ThePlayer, ...)
                end
            else
                api.SendModRPCToServer(api.GetModRPC(namespace, event), ...)
            end
        end)
    end
    return function(player, book)
        local state = ledger()
        if not state or not owned(player, book) then
            return false
        end
        to_client(player, "open", book, open_catalog, state.published_day, json.encode(state.updates))
        return true
    end
end

return M
