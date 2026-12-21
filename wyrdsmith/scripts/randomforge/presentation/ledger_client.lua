local json = require("json")
local TextFor = require("randomforge/language").Text
local Tables = require("randomforge/history/ledger_tables")

local M = {}
local catalog, send, screen
local current_world
local ranks = setmetatable({}, { __mode = "k" })
local change_epoch, change_day, updates, seen = 0, 0, {}, {}
local focused_tile, rank_retry
local rank_cache_time = 5
-- A single retry outlasts the server's 0.2-second per-player cooldown.
local rank_retry_delay = 0.35

function M.Install(entries, request)
    catalog, send = entries, request
end

local function cancel_rank_retry()
    if rank_retry then
        rank_retry:Cancel()
        rank_retry = nil
    end
end

local function use_world()
    if TheWorld ~= current_world then
        cancel_rank_retry()
        focused_tile = nil
        current_world = TheWorld
        ranks = setmetatable({}, { __mode = "k" })
        change_epoch, change_day, updates, seen = 0, 0, {}, {}
    end
end

local function has_update(prefab)
    local board = Tables.Board(prefab)
    return updates[board] == true and not seen[board]
end

function M.Focus(item, retry)
    if send == nil or item == nil or not item:IsValid() or catalog.by_prefab[item.prefab] == nil then
        return
    end
    use_world()
    local previous = ranks[item]
    if previous and previous.received_at and GetTime() - previous.received_at < rank_cache_time then
        return
    end
    ranks[item] = { value = previous and previous.value, requested_at = GetTime(), retried = retry }
    send("rank", item)
    return true
end

local function refresh_focused_rank()
    cancel_rank_retry()
    local tile = focused_tile
    local item = tile and tile.item
    if tile and tile.focus and M.Focus(item) and ranks[item] and not ranks[item].received_at then
        rank_retry = tile.inst:DoTaskInTime(rank_retry_delay, function()
            rank_retry = nil
            if TheWorld == current_world and focused_tile == tile and tile.focus and tile.item == item then
                M.Focus(item)
            end
        end)
    end
end

local function context_epoch(day, epoch)
    epoch = epoch == nil and 0 or epoch
    if
        (epoch ~= 0 and not Tables.ValidDay(epoch))
        or epoch < change_epoch
        or (day ~= nil and day ~= 0 and not Tables.ValidDay(day))
        or (epoch == change_epoch and day ~= nil and day < change_day)
    then
        return nil
    end
    return epoch
end

local function switch_epoch(epoch, day)
    if epoch <= change_epoch then
        return false
    end
    change_epoch, change_day, updates, seen = epoch, day, {}, {}
    ranks = setmetatable({}, { __mode = "k" })
    return true
end

local function refresh_tooltip()
    if focused_tile and focused_tile.focus and focused_tile.UpdateTooltip then
        focused_tile:UpdateTooltip()
    end
    refresh_focused_rank()
end

local function refresh_open_board()
    if screen and TheFrontEnd and screen == TheFrontEnd:GetActiveScreen() then
        screen:RefreshBoard()
    end
end

local function apply_updates(day, payload, epoch)
    epoch = context_epoch(day, epoch)
    if epoch == nil or day == nil or type(payload) ~= "string" or #payload > 8192 then
        return
    end
    local ok, changes = pcall(json.decode, payload)
    if not ok or type(changes) ~= "table" then
        return
    end
    local new_day = change_day ~= day
    local new_epoch = switch_epoch(epoch, day)
    change_day, updates = day, Tables.ReadUpdates(changes)
    if new_day then
        seen = {}
        ranks = setmetatable({}, { __mode = "k" })
    end
    if new_day or new_epoch then
        refresh_tooltip()
        refresh_open_board()
    end
    return true
end

function M.RankLine(item)
    local entry = TheWorld == current_world and ranks[item]
    local value = entry and entry.value
    if type(value) == "number" then
        return string.format(TextFor("历史锻造榜 · 第 %d 名", "Forge Ledger · Rank %d"), value)
    elseif value == "unrecorded" then
        return TextFor("历史锻造榜 · 未收录", "Forge Ledger · Unrecorded")
    elseif value == "pending" then
        return TextFor("历史锻造榜 · 待下次更新", "Forge Ledger · Pending publication")
    elseif value == "outside" then
        return TextFor("历史锻造榜 · 未进前十", "Forge Ledger · Outside the top ten")
    end
end

function M.ControllerRankLine(item, focus_changed)
    use_world()
    local entry = ranks[item]
    if entry == nil or focus_changed then
        M.Focus(item)
    elseif entry.received_at == nil and not entry.retried and GetTime() - entry.requested_at >= rank_retry_delay then
        M.Focus(item, true)
    end
    return M.RankLine(item)
end

function M.Receive(event, ...)
    use_world()
    if event == "updates" then
        if not apply_updates(...) then
            return
        end
        if screen and TheFrontEnd and screen == TheFrontEnd:GetActiveScreen() then
            screen:RefreshBadges()
        end
        return true
    elseif event == "rank" then
        local item, value, day, epoch = ...
        epoch = context_epoch(day, epoch)
        if epoch == nil or not (item and item:IsValid() and ranks[item]) then
            return
        end
        local new_epoch = switch_epoch(epoch, day or 0)
        ranks[item] = { value = value, received_at = GetTime() }
        if focused_tile and focused_tile.item == item then
            cancel_rank_retry()
        elseif new_epoch then
            refresh_tooltip()
        end
        item:PushEvent("rf_ledger_rank_dirty")
        if new_epoch then
            refresh_open_board()
        end
    elseif event == "open" then
        local book, payload, day, changes, epoch = ...
        if
            ThePlayer == nil
            or not book
            or not book:IsValid()
            or TheFrontEnd == nil
            or screen and screen == TheFrontEnd:GetActiveScreen()
        then
            return
        end
        if type(payload) ~= "string" or #payload > 8192 then
            return
        end
        local ok, rows = pcall(json.decode, payload)
        if not ok or type(rows) ~= "table" then
            return
        end
        local items = {}
        for index, row in ipairs(rows) do
            if
                type(row) ~= "table"
                or not Tables.ValidPrefab(row[1])
                or (row[2] ~= "weapon" and row[2] ~= "fixed_armor" and row[2] ~= "hybrid")
            then
                return
            end
            items[index] = { prefab = row[1], kind = row[2] }
        end
        local Screen = require("screens/rf_forge_ledger")
        if not apply_updates(day, changes, epoch) then
            return
        end
        screen = Screen(book, items, send, has_update)
        TheFrontEnd:PushScreen(screen)
    elseif event == "board" and screen and TheFrontEnd and screen == TheFrontEnd:GetActiveScreen() then
        local book, request, prefab, day, payload, epoch = ...
        epoch = context_epoch(day, epoch)
        if epoch ~= nil and day ~= nil and book == screen.book and type(payload) == "string" and #payload <= 8192 then
            local ok, rows = pcall(json.decode, payload)
            if ok and screen:Board(request, prefab, day, Tables.ReadView(rows)) then
                if switch_epoch(epoch, day) then
                    refresh_tooltip()
                    screen:RefreshBadges()
                end
                if day == change_day then
                    seen[Tables.Board(prefab)] = true
                end
            end
        end
    end
end

function M.InstallTile(tile)
    local item = tile.item
    if item == nil then
        return
    end
    local gain = tile.OnGainFocus
    tile.OnGainFocus = function(self, ...)
        use_world()
        focused_tile = self
        refresh_focused_rank()
        if gain then
            return gain(self, ...)
        end
    end
    local function clear_focus()
        if focused_tile == tile then
            focused_tile = nil
            cancel_rank_retry()
        end
    end
    local lose = tile.OnLoseFocus
    tile.OnLoseFocus = function(self, ...)
        clear_focus()
        if lose then
            return lose(self, ...)
        end
    end
    tile.inst:ListenForEvent("onremove", clear_focus)
    tile.inst:ListenForEvent("rf_ledger_rank_dirty", function()
        if tile.focus and tile.UpdateTooltip then
            tile:UpdateTooltip()
        end
    end, item)
end

return M
