local Tables = require("randomforge/history/ledger_tables")
local Rules = require("randomforge/equipment/quality_rules")

local M = {}

function M.Key(row)
    return string.format("%d:%d", row.quality, row.strength)
end

-- The first ten of each equal-score group suffice under any quality/strength curve.
function M.Admit(pool, row)
    local key = M.Key(row)
    pool[key] = pool[key] or {}
    return Tables.Admit(pool[key], row)
end

function M.Merge(destination, source)
    for _, rows in pairs(source or {}) do
        for _, row in ipairs(rows) do
            M.Admit(destination, row)
        end
    end
end

function M.Top(pool, pending)
    local top = {}
    for _, groups in ipairs({ pool or {}, pending or {} }) do
        for _, rows in pairs(groups) do
            for _, row in ipairs(rows) do
                Tables.Admit(top, row)
            end
        end
    end
    return top
end

function M.Read(saved, legacy)
    local pools = {}
    for prefab, group in pairs(type(saved) == "table" and saved or {}) do
        if Tables.ValidPrefab(prefab) and type(group) == "table" then
            local pool = {}
            for key, rows in pairs(group) do
                for _, row in ipairs(Tables.ReadRows(rows)) do
                    if key == M.Key(row) then
                        M.Admit(pool, row)
                    end
                end
            end
            pools[prefab] = pool
        end
    end
    for prefab, rows in pairs(Tables.ReadBoards(legacy)) do
        pools[prefab] = pools[prefab] or {}
        for _, row in ipairs(rows) do
            M.Admit(pools[prefab], row)
        end
    end
    return pools
end

function M.Curve()
    local values = {}
    for quality = 1, 8 do
        for strength = 0, 10 do
            values[#values + 1] = string.format("%.17g", Rules.Multiplier(quality, strength))
        end
    end
    local curve = table.concat(values, "|")
    local hash = 0
    for i = 1, #curve do
        hash = (hash * 65599 + curve:byte(i)) % 4294967296
    end
    return string.format("%08x", hash)
end

return M
