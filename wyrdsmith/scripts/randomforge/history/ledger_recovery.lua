local Tables = require("randomforge/history/ledger_tables")

local M = {}

local function digest(value)
    local first, second = 0, 0
    for index = 1, #value do
        local byte = value:byte(index)
        first = (first * 65599 + byte) % 4294967296
        second = (second * 131 + byte) % 4294967291
    end
    return string.format("%08x%08x", first, second)
end

function M.ValidDigest(value)
    return type(value) == "string" and #value == 16 and value:match("^[0-9a-f]+$") ~= nil
end

function M.ValidGroup(group)
    return type(group) == "string" and (group:match("^[1-8]:%d$") or group:match("^[1-8]:10$")) ~= nil
end

function M.FromShard(row, shard)
    local prefix = tostring(shard) .. "-"
    return row.id:sub(1, #prefix) == prefix
end

function M.RunKey(instance)
    local system, timer = rawget(_G, "os"), rawget(_G, "GetTimeReal")
    return digest(table.concat({ tostring(instance), system and system.time() or 0, timer and timer() or 0 }, ":"))
end

function M.List(rows)
    local members = {}
    for _, row in ipairs(rows) do
        -- Use the same precision as the Lua number written by the shard JSON codec.
        members[#members + 1] = table.concat({ row.id, row.day, row.order_day, tostring(row.elapsed) }, ":")
            .. "\0"
            .. (row.forger or "")
            .. "\0"
            .. (row.forger_id or "")
    end
    return #members > 0 and digest(table.concat(members, "\0")) or ""
end

local function summarize(entries)
    local parts = {}
    for key, value in pairs(entries) do
        parts[#parts + 1] = key .. "=" .. value
    end
    table.sort(parts)
    return digest(table.concat(parts, ";"))
end

function M.New(saved)
    local index = { groups = {}, boards = {} }
    for prefab, groups in pairs(type(saved) == "table" and saved or {}) do
        if Tables.ValidPrefab(prefab) and type(groups) == "table" then
            local valid = {}
            for group, fingerprint in pairs(groups) do
                if M.ValidGroup(group) and M.ValidDigest(fingerprint) then
                    valid[group] = fingerprint
                end
            end
            if next(valid) then
                index.groups[prefab], index.boards[prefab] = valid, summarize(valid)
            end
        end
    end
    return index
end

function M.FromPool(pools)
    local fingerprints = {}
    for prefab, groups in pairs(pools) do
        fingerprints[prefab] = {}
        for group, rows in pairs(groups) do
            fingerprints[prefab][group] = M.List(rows)
        end
    end
    return M.New(fingerprints)
end

function M.Get(index, prefab, group)
    return (index.groups[prefab] or {})[group] or ""
end

function M.Set(index, prefab, group, fingerprint)
    local groups = index.groups[prefab] or {}
    groups[group] = fingerprint
    if next(groups) then
        index.groups[prefab] = groups
        index.boards[prefab] = summarize(groups)
    else
        index.groups[prefab], index.boards[prefab] = nil, nil
    end
    index.digest = nil
end

function M.Summary(index)
    if index.digest == nil then
        index.digest = summarize(index.boards)
    end
    return index.digest
end

return M
