local json = require("json")
local Tables = require("randomforge/history/ledger_tables")
local Pool = require("randomforge/history/ledger_pool")
local Recovery = require("randomforge/history/ledger_recovery")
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
    local function receive_notice(day, changes, epoch, show_notice)
        if client.Receive("updates", day, changes, epoch) and show_notice ~= false then
            announce(day)
        end
    end
    local function to_client(player, event, ...)
        if player == ThePlayer and client then
            if event == "notice" then
                receive_notice(...)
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
    local function notify(state, show_notice)
        local changes = json.encode(state.updates)
        for _, player in ipairs(AllPlayers) do
            to_client(player, "notice", state.published_day, changes, state.view_epoch or 0, show_notice ~= false)
        end
    end
    local function notice_cave(state, day, should_notify)
        if Tables.ValidDay(day) and day > (state.noticed_day or 0) then
            state.noticed_day = day
            if should_notify then
                notify(state)
                return true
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
        to_shard(destination, "start", state.published_day, count, state.curve, state.candidate_revision, state.run_key)
        for prefab in pairs(boards) do
            to_shard(
                destination,
                "board",
                state.published_day,
                prefab,
                json.encode(state.published[prefab] or {}),
                state.updates[prefab] == true,
                json.encode(state.candidates[prefab] or {}),
                state.run_key
            )
        end
        to_shard(destination, "finish", state.published_day, is_publication == true, state.run_key)
    end

    local function request_sync(state)
        to_shard(
            target,
            "sync",
            state.published_day,
            state.synced_curve or "",
            state.candidate_revision,
            Recovery.Summary(state.recovery),
            state.synced_run or ""
        )
    end

    local function sync_pending(state, prefab)
        state.candidate_revision = state.candidate_revision + 1
        local rows = json.encode(state.candidates[prefab] or {})
        peers(function(shard)
            to_shard(shard, "pending", state.published_day, state.candidate_revision, prefab, rows, state.run_key)
        end)
    end

    api.AddShardModRPCHandler(namespace, "submit", function(source, prefab, group, payload, base, fingerprint, offered)
        local state = ledger()
        if
            not state
            or not state.inst.ismastershard
            or not Tables.ValidPrefab(prefab)
            or not Recovery.ValidGroup(group)
        then
            return
        end
        local ids, accepted, changed = {}, {}, false
        local rows = Tables.ReadRows(decode(payload))
        for _, row in ipairs(rows) do
            if Pool.Key(row) == group and Recovery.FromShard(row, source) then
                changed = state:Receive(prefab, row) or changed
                ids[row.id] = true
                accepted[#accepted + 1] = row
            end
        end
        if #accepted > 0 and #accepted == #rows and Recovery.ValidDigest(fingerprint) then
            local checkpoint = state:SourceCheckpoint(source)
            local known = Recovery.Get(checkpoint, prefab, group)
            if
                base == known
                or Recovery.ValidDigest(offered) and offered == known
                or base == false and Recovery.List(accepted) == fingerprint
            then
                Recovery.Set(checkpoint, prefab, group, fingerprint)
            end
        end
        if changed then
            sync_pending(state, prefab)
        end
        to_shard(
            source,
            "received",
            prefab,
            group,
            json.encode(ids),
            state.published_day,
            state.candidate_revision,
            state.run_key
        )
    end)
    api.AddShardModRPCHandler(namespace, "received", function(source, prefab, group, payload, day, revision, run_key)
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
                run_key == state.synced_run
                and state.synced_curve == state.curve
                and (state.published_day > day or state.published_day == day and state.candidate_revision >= revision)
            then
                state:Acknowledge(prefab, group, ids)
            else
                request_sync(state)
            end
        end
    end)
    api.AddShardModRPCHandler(namespace, "sync", function(source, day, curve, revision, fingerprint, known_run)
        local state = ledger()
        if not state or not state.inst.ismastershard then
            return
        end
        local checkpoint
        if Recovery.ValidDigest(fingerprint) then
            checkpoint = state:SourceCheckpoint(source)
        end
        local needs_recovery = checkpoint ~= nil and fingerprint ~= Recovery.Summary(checkpoint)
        if
            needs_recovery
            or known_run ~= nil and known_run ~= state.run_key
            or day ~= state.published_day
            or curve ~= state.curve
            or revision ~= state.candidate_revision
        then
            send_board(state, source)
        end
        if needs_recovery then
            to_shard(source, "reconcile", json.encode(checkpoint.boards))
        end
    end)
    api.AddShardModRPCHandler(namespace, "pending", function(source, day, revision, prefab, payload, run_key)
        local state = ledger()
        if
            state
            and not state.inst.ismastershard
            and tostring(source) == target
            and run_key == state.synced_run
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
    api.AddShardModRPCHandler(namespace, "start", function(source, day, count, curve, revision, run_key)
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
            and (Recovery.ValidDigest(run_key) or run_key == nil and state.synced_run == nil)
            and not (state.retired_runs and state.retired_runs[run_key])
            and (
                run_key == nil
                or run_key ~= state.synced_run
                or day > state.published_day
                or day == state.published_day and revision >= state.candidate_revision
            )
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
                run_key = run_key,
            }
        end
    end)
    api.AddShardModRPCHandler(namespace, "board", function(source, day, prefab, payload, updated, candidates, run_key)
        local state = ledger()
        local sync = state and state.ledger_sync
        if
            sync
            and tostring(source) == target
            and sync.day == day
            and sync.run_key == run_key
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
    api.AddShardModRPCHandler(namespace, "finish", function(source, day, is_publication, run_key)
        local state = ledger()
        local sync = state and state.ledger_sync
        if
            sync
            and tostring(source) == target
            and sync.day == day
            and sync.run_key == run_key
            and sync.received == sync.count
        then
            local was_synced = state.synced_curve ~= nil or state.published_day > 0
            local changed_day = state.published_day ~= day
            local changed_run = state.synced_run ~= run_key
            if changed_run then
                if state.synced_run then
                    state.retired_runs = state.retired_runs or {}
                    state.retired_runs[state.synced_run] = true
                end
                state.synced_run = run_key
                state.view_epoch = state.view_epoch + 1
            end
            state.published_day, state.published, state.updates = day, sync.boards, sync.updates
            state.candidates, state.candidate_revision, state.synced_curve = sync.candidates, sync.revision, sync.curve
            state.ledger_sync = nil
            -- A first catch-up establishes the baseline. Later snapshots can deliver a missed notice.
            if
                not notice_cave(state, day, was_synced or is_publication == true)
                and (changed_run or changed_day and was_synced)
            then
                notify(state, false)
            end
            if state.flush and next(state.outbox) ~= nil then
                state.flush()
            end
        end
    end)
    api.AddShardModRPCHandler(namespace, "notice", function(source, day, run_key)
        local state = ledger()
        if
            state
            and not state.inst.ismastershard
            and tostring(source) == target
            and state.published_day == day
            and run_key == state.synced_run
        then
            notice_cave(state, day, true)
        end
    end)
    api.AddShardModRPCHandler(namespace, "reconcile", function(source, payload)
        local state = ledger()
        local known = decode(payload)
        if not state or state.inst.ismastershard or tostring(source) ~= target or not known then
            return
        end
        for prefab, fingerprint in pairs(state.recovery.boards) do
            if fingerprint ~= known[prefab] then
                to_shard(target, "compare", prefab, json.encode(state.recovery.groups[prefab]))
            end
        end
        for prefab in pairs(known) do
            if Tables.ValidPrefab(prefab) and state.recovery.boards[prefab] == nil then
                to_shard(target, "compare", prefab, json.encode({}))
            end
        end
    end)
    api.AddShardModRPCHandler(namespace, "compare", function(source, prefab, payload)
        local state = ledger()
        local offered = decode(payload)
        if not state or not state.inst.ismastershard or not Tables.ValidPrefab(prefab) or not offered then
            return
        end
        local checkpoint = state:SourceCheckpoint(source)
        for group in pairs(checkpoint.groups[prefab] or {}) do
            if offered[group] == nil then
                Recovery.Set(checkpoint, prefab, group, nil)
            end
        end
        local missing = {}
        for group, fingerprint in pairs(offered) do
            if
                Recovery.ValidGroup(group)
                and Recovery.ValidDigest(fingerprint)
                and fingerprint ~= Recovery.Get(checkpoint, prefab, group)
            then
                missing[#missing + 1] = group
            end
        end
        if #missing > 0 then
            to_shard(source, "replay", prefab, json.encode(missing))
        end
    end)
    api.AddShardModRPCHandler(namespace, "replay", function(source, prefab, payload)
        local state = ledger()
        local missing = decode(payload)
        if
            not state
            or state.inst.ismastershard
            or tostring(source) ~= target
            or not Tables.ValidPrefab(prefab)
            or not missing
        then
            return
        end
        local pool = state.recovery_pool[prefab] or {}
        for _, group in ipairs(missing) do
            if Recovery.ValidGroup(group) and pool[group] then
                to_shard(
                    target,
                    "submit",
                    prefab,
                    group,
                    json.encode(pool[group]),
                    false,
                    Recovery.Get(state.recovery, prefab, group)
                )
            end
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
                        to_shard(shard, "notice", day, state.run_key)
                    end)
                end
            end
            world:WatchWorldState("cycles", refresh)
            world:DoTaskInTime(0, refresh)
        else
            local function submit()
                for prefab, groups in pairs(state.outbox) do
                    for group, rows in pairs(groups) do
                        local sync = (state.outbox_sync[prefab] or {})[group]
                        local fingerprint = Recovery.Get(state.recovery, prefab, group)
                        -- A restored outbox may only contain part of its recovery group.
                        to_shard(
                            target,
                            "submit",
                            prefab,
                            group,
                            json.encode(rows),
                            sync and sync.base or "unknown",
                            fingerprint,
                            sync and sync.offered or ""
                        )
                        if sync then
                            sync.offered = fingerprint
                            sync.ids = {}
                            for _, row in ipairs(rows) do
                                sync.ids[row.id] = true
                            end
                        end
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
                    request_sync(state)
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
            json.encode(Tables.View(state.published[Tables.Board(prefab)], player.userid)),
            state.view_epoch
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
            to_client(player, "rank", item, status or "", state.published_day, state.view_epoch)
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
    api.AddClientModRPCHandler(namespace, "notice", function(...)
        if client then
            receive_notice(...)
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
        to_client(player, "open", book, open_catalog, state.published_day, json.encode(state.updates), state.view_epoch)
        return true
    end
end

return M
