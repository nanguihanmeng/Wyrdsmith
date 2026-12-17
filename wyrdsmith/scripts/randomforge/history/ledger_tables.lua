local Rules = require("randomforge/equipment/quality_rules")
local History = require("randomforge/history/history_data")
local Upgrade = require("randomforge/equipment/upgrade_identity")

local M = { limit = 10, period = 7 }

function M.Board(prefab)
    for original, upgraded in pairs(Upgrade.PAIRS) do
        if prefab == upgraded then
            return original
        end
    end
    return prefab
end

function M.ValidPrefab(prefab)
    return type(prefab) == "string" and #prefab <= 96 and prefab:match("^[%w_]+$") ~= nil
end

function M.ValidID(id)
    return type(id) == "string" and #id <= 72 and id:match("^[%w_%-]+$") ~= nil
end

function M.ValidDay(day)
    return type(day) == "number" and day >= 1 and day <= History.MAX_INT and day % 1 == 0
end

function M.Row(id, q, s, forger, day, order_day, elapsed, forger_id)
    if
        not M.ValidID(id)
        or not Rules.IsValid(q, s)
        or not M.ValidDay(day)
        or not M.ValidDay(order_day)
        or type(elapsed) ~= "number"
        or elapsed < 0
        or elapsed >= 1
        or elapsed ~= elapsed
    then
        return nil
    end
    local name = History.SanitizeName(forger)
    if forger ~= nil and name == nil then
        return nil
    end
    return {
        id = id,
        quality = q,
        strength = s,
        forger = name,
        forger_id = History.ValidForgerID(forger_id) and forger_id or nil,
        day = day,
        order_day = order_day,
        elapsed = elapsed,
        score = Rules.Multiplier(q, s),
    }
end

function M.ReadRow(row)
    if type(row) == "table" then
        return M.Row(row.id, row.quality, row.strength, row.forger, row.day, row.order_day, row.elapsed, row.forger_id)
    end
end

function M.View(rows, userid)
    local view = {}
    for index, row in ipairs(rows or {}) do
        view[index] = {
            quality = row.quality,
            strength = row.strength,
            forger = row.forger,
            day = row.day,
            score = row.score,
            mine = row.forger_id ~= nil and row.forger_id == userid,
        }
    end
    return view
end

function M.ReadView(rows)
    local view = {}
    if type(rows) == "table" then
        for index = 1, math.min(M.limit, #rows) do
            local row = rows[index]
            if
                type(row) == "table"
                and Rules.IsValid(row.quality, row.strength)
                and M.ValidDay(row.day)
                and (row.forger == nil or History.SanitizeName(row.forger) ~= nil)
            then
                view[#view + 1] = {
                    quality = row.quality,
                    strength = row.strength,
                    day = row.day,
                    forger = History.SanitizeName(row.forger),
                    score = Rules.Multiplier(row.quality, row.strength),
                    mine = row.mine == true,
                }
            end
        end
    end
    return view
end

local function before(a, b)
    if a.score ~= b.score then
        return a.score > b.score
    elseif a.day ~= b.day then
        return a.day < b.day
    elseif a.order_day ~= b.order_day then
        return a.order_day < b.order_day
    elseif a.elapsed ~= b.elapsed then
        return a.elapsed < b.elapsed
    end
    return a.id < b.id
end

function M.Admit(rows, entry)
    if not M.Passes(rows, entry) then
        return false
    end
    for _, row in ipairs(rows) do
        if row.id == entry.id then
            return false
        end
    end
    local index = #rows + 1
    while index > 1 and before(entry, rows[index - 1]) do
        index = index - 1
    end
    table.insert(rows, index, entry)
    rows[M.limit + 1] = nil
    return true
end

function M.Passes(rows, entry)
    return rows == nil or #rows < M.limit or before(entry, rows[M.limit])
end

function M.ReadRows(saved)
    local rows = {}
    if type(saved) == "table" then
        for index = 1, math.min(M.limit, #saved) do
            local entry = M.ReadRow(saved[index])
            if entry then
                M.Admit(rows, entry)
            end
        end
    end
    return rows
end

function M.ReadBoards(saved)
    local boards = {}
    if type(saved) == "table" then
        for prefab, rows in pairs(saved) do
            if M.ValidPrefab(prefab) then
                boards[prefab] = M.ReadRows(rows)
            end
        end
    end
    return boards
end

function M.SameRanking(a, b)
    a, b = a or {}, b or {}
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then
        return false
    end
    for index, row in ipairs(a) do
        local previous = b[index]
        if
            type(row) ~= "table"
            or type(previous) ~= "table"
            or row.id ~= previous.id
            or row.score ~= previous.score
        then
            return false
        end
    end
    return true
end

function M.ReadUpdates(saved)
    local updates = {}
    if type(saved) == "table" then
        for prefab, updated in pairs(saved) do
            if updated == true and M.ValidPrefab(prefab) then
                updates[prefab] = true
            end
        end
    end
    return updates
end

function M.NextPublication(first_day, published_day, today)
    local due = first_day + math.floor((today - first_day) / M.period) * M.period
    return due > first_day and due > published_day and due or nil
end

return M
