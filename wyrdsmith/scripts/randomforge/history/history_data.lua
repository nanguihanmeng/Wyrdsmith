-- forge-history-1.0
-- Pure Lua 5.1 forge-history record data contract.
--
-- Self-contained: depends only on the Lua 5.1 standard library
-- (string / table / type / pairs / rawget / math.huge). It does NOT read or
-- write game globals, JSON, metatables, the filesystem, the clock or any RNG.
--
-- Integrated and independently verified by the host alongside native tests.
--
-- Record shape:
--   {
--     schema   = 1,
--     version  = "forge-history-1.0",
--     forger   = <optional clean string>,
--     day      = <optional positive integer, 1..2147483647>,
--     bosses   = { [<boss id>] = <positive integer, 1..2147483647> },
--     complete = <boolean>,
--   }
-- complete == true  -> current legitimate newly crafted item.
-- complete == false -> partial known history (feature introduced on an old item).
-- Missing history is UNKNOWN: never invent an old name/day.

local M = {}

M.VERSION = "forge-history-1.0"
M.SCHEMA = 1

M.MAX_INT = 2147483647 -- signed 32-bit max used for day and counts
M.MAX_NAME_CODEPOINTS = 64 -- forger name code-point ceiling
M.MAX_NAME_BYTES = 192 -- forger name byte ceiling

function M.ValidForgerID(value)
    return type(value) == "string" and #value <= 96 and value:match("^[%w_%-]+$") ~= nil
end
M.MAX_BOSS_ENTRIES = 64 -- distinct boss id ceiling
M.MAX_KEY_BYTES = 48 -- boss id byte ceiling

local type = type
local pairs = pairs
local rawget = rawget
local sbyte = string.byte
local ssub = string.sub
local smatch = string.match
local tconcat = table.concat
local math_huge = math.huge

--------------------------------------------------------------------------------
-- UTF-8 (strict) -- Lua 5.1 has no utf8 library, so decoding is manual.
--------------------------------------------------------------------------------

-- Byte length of a valid strictly-encoded UTF-8 sequence starting at s[i],
-- or 0 when the byte at s[i] does not begin a valid sequence. Rejects
-- overlong forms, UTF-16 surrogates (U+D800..U+DFFF) and code points above
-- U+10FFFF.
local function utf8_len(s, i)
    local b1 = sbyte(s, i)
    if not b1 then
        return 0
    end
    if b1 < 0x80 then
        return 1
    end
    if b1 >= 0xC2 and b1 <= 0xDF then
        local b2 = sbyte(s, i + 1)
        if b2 and b2 >= 0x80 and b2 <= 0xBF then
            return 2
        end
        return 0
    end
    if b1 >= 0xE0 and b1 <= 0xEF then
        local b2 = sbyte(s, i + 1)
        local b3 = sbyte(s, i + 2)
        if not b2 or not b3 then
            return 0
        end
        if b2 < 0x80 or b2 > 0xBF then
            return 0
        end
        if b3 < 0x80 or b3 > 0xBF then
            return 0
        end
        if b1 == 0xE0 and b2 < 0xA0 then
            return 0
        end
        if b1 == 0xED and b2 > 0x9F then
            return 0
        end
        return 3
    end
    if b1 >= 0xF0 and b1 <= 0xF4 then
        local b2 = sbyte(s, i + 1)
        local b3 = sbyte(s, i + 2)
        local b4 = sbyte(s, i + 3)
        if not b2 or not b3 or not b4 then
            return 0
        end
        if b2 < 0x80 or b2 > 0xBF then
            return 0
        end
        if b3 < 0x80 or b3 > 0xBF then
            return 0
        end
        if b4 < 0x80 or b4 > 0xBF then
            return 0
        end
        if b1 == 0xF0 and b2 < 0x90 then
            return 0
        end
        if b1 == 0xF4 and b2 > 0x8F then
            return 0
        end
        return 4
    end
    return 0
end

-- ASCII control (0x00-0x1F, 0x7F) and the ASCII space (0x20). Only single-byte
-- ASCII tokens can ever satisfy this; multi-byte code points are never matched.
local function is_ascii_space_or_control(b)
    return b < 0x20 or b == 0x20 or b == 0x7F
end

--------------------------------------------------------------------------------
-- SanitizeName
--------------------------------------------------------------------------------

-- Returns a clean display name, or nil.
--   * nil / non-string / empty input -> nil
--   * invalid UTF-8 bytes -> "?" (one per invalid byte)
--   * runs of ASCII control / whitespace -> a single space, then trimmed
--   * truncated to MAX_NAME_CODEPOINTS code points AND MAX_NAME_BYTES bytes,
--     always on a code-point boundary (never a broken UTF-8 sequence)
--   * a result that is empty after sanitizing -> nil
function M.SanitizeName(value)
    if type(value) ~= "string" then
        return nil
    end
    if #value == 0 then
        return nil
    end

    -- Pass 1: decode to single code points, collapse whitespace/control runs.
    local tokens = {}
    local pending_space = false
    local i = 1
    local n = #value
    while i <= n do
        local l = utf8_len(value, i)
        if l == 0 then
            -- invalid byte -> "?"
            if pending_space and #tokens > 0 then
                tokens[#tokens + 1] = " "
            end
            pending_space = false
            tokens[#tokens + 1] = "?"
            i = i + 1
        else
            local b = sbyte(value, i)
            if l == 1 and is_ascii_space_or_control(b) then
                pending_space = true -- collapse run; leading run is dropped
            else
                if pending_space and #tokens > 0 then
                    tokens[#tokens + 1] = " "
                end
                pending_space = false
                tokens[#tokens + 1] = ssub(value, i, i + l - 1)
            end
            i = i + l
        end
    end
    -- A trailing whitespace run leaves pending_space true and is simply dropped.

    -- Pass 2: truncate to code-point and byte ceilings.
    local parts = {}
    local bytes = 0
    local cps = 0
    for idx = 1, #tokens do
        if cps >= M.MAX_NAME_CODEPOINTS then
            break
        end
        local piece = tokens[idx]
        local plen = #piece
        if bytes + plen > M.MAX_NAME_BYTES then
            break
        end
        parts[#parts + 1] = piece
        bytes = bytes + plen
        cps = cps + 1
    end

    -- Pass 3: drop any trailing space left by truncation (no whitespace artifacts).
    while #parts > 0 and parts[#parts] == " " do
        parts[#parts] = nil
    end

    local result = tconcat(parts)
    if result == "" then
        return nil
    end
    return result
end

--------------------------------------------------------------------------------
-- scalar helpers
--------------------------------------------------------------------------------

-- true only for a positive integer in [1, MAX_INT], rejecting NaN, both
-- infinities, fractions, non-numbers and out-of-range values.
local function is_positive_int(v)
    if type(v) ~= "number" then
        return false
    end
    if v ~= v then
        return false
    end -- NaN
    if v == math_huge or v == -math_huge then
        return false
    end
    if v % 1 ~= 0 then
        return false
    end -- fraction
    if v < 1 then
        return false
    end
    if v > M.MAX_INT then
        return false
    end
    return true
end

-- Boss id / kill id: a string, <= MAX_KEY_BYTES bytes, matching
-- ^[a-z][a-z0-9_]*$.
local function is_valid_key(k)
    if type(k) ~= "string" then
        return false
    end
    if #k > M.MAX_KEY_BYTES then
        return false
    end
    if not smatch(k, "^[a-z][a-z0-9_]*$") then
        return false
    end
    return true
end

--------------------------------------------------------------------------------
-- New
--------------------------------------------------------------------------------

-- Fresh record. The name is sanitized; an invalid/absent day is omitted;
-- complete defaults to true; bosses starts empty. Never invents old metadata.
function M.New(name, day, complete)
    local record = {
        schema = M.SCHEMA,
        version = M.VERSION,
        bosses = {},
    }
    if complete == false then
        record.complete = false
    else
        record.complete = true
    end
    local clean = M.SanitizeName(name)
    if clean ~= nil then
        record.forger = clean
    end
    if is_positive_int(day) then
        record.day = day
    end
    return record
end

--------------------------------------------------------------------------------
-- Validate
--------------------------------------------------------------------------------

-- Returns (true, nil) for a well-formed record, or (false, reason) otherwise.
-- Raw reads are used so a metatable cannot smuggle record fields.
-- An unknown record version is rejected here (no implicit migration); the
-- caller preserves the raw blob independently from combat identity.
function M.Validate(record)
    if type(record) ~= "table" then
        return false, "record must be a table"
    end
    if rawget(record, "schema") ~= M.SCHEMA then
        return false, "invalid or missing schema"
    end
    if rawget(record, "version") ~= M.VERSION then
        return false, "unknown or missing record version"
    end
    if type(rawget(record, "complete")) ~= "boolean" then
        return false, "complete must be a boolean"
    end

    local day = rawget(record, "day")
    if day ~= nil and not is_positive_int(day) then
        return false, "invalid day"
    end

    local forger = rawget(record, "forger")
    if forger ~= nil then
        if type(forger) ~= "string" then
            return false, "forger must be a string"
        end
        if M.SanitizeName(forger) ~= forger then
            return false, "forger is not sanitized"
        end
    end
    local forger_id = rawget(record, "forger_id")
    if forger_id ~= nil and not M.ValidForgerID(forger_id) then
        return false, "invalid forger identity"
    end

    local bosses = rawget(record, "bosses")
    if type(bosses) ~= "table" then
        return false, "bosses must be a table"
    end
    local n = 0
    for k, v in pairs(bosses) do
        n = n + 1
        if n > M.MAX_BOSS_ENTRIES then
            return false, "too many boss entries"
        end
        if not is_valid_key(k) then
            return false, "invalid boss id"
        end
        if not is_positive_int(v) then
            return false, "invalid boss count"
        end
    end

    return true, nil
end

--------------------------------------------------------------------------------
-- Copy
--------------------------------------------------------------------------------

-- Deep independent clone of a valid record (known fields only), or nil.
-- Preserves complete == false, optional fields and every boss entry. The
-- returned table shares no mutable state with the input.
function M.Copy(record)
    if type(record) ~= "table" then
        return nil
    end
    local ok = M.Validate(record)
    if not ok then
        return nil
    end

    local out = {
        schema = M.SCHEMA,
        version = M.VERSION,
        complete = rawget(record, "complete"),
        bosses = {},
    }
    local forger = rawget(record, "forger")
    if forger ~= nil then
        out.forger = forger
    end
    out.forger_id = rawget(record, "forger_id")
    local day = rawget(record, "day")
    if day ~= nil then
        out.day = day
    end
    for k, v in pairs(rawget(record, "bosses")) do
        out.bosses[k] = v
    end
    return out
end

--------------------------------------------------------------------------------
-- AddKill
--------------------------------------------------------------------------------

-- Returns a NEW cloned record with the kill count incremented, or (nil, reason).
-- The input is never mutated. A nil record seeds a partial record
-- (New(nil, nil, false)) so its first known kill can be recorded without
-- inventing old metadata or marking it complete.
--
-- Counts saturate at MAX_INT. The distinct-entry ceiling is enforced so the
-- result stays valid; unknown boss entries are carried over unchanged.
function M.AddKill(record, id)
    if not is_valid_key(id) then
        return nil, "invalid boss id"
    end

    local base
    if record == nil then
        base = M.New(nil, nil, false)
    else
        if type(record) ~= "table" then
            return nil, "record must be a table"
        end
        local ok, reason = M.Validate(record)
        if not ok then
            return nil, reason
        end
        base = M.Copy(record)
        if base == nil then
            return nil, "could not copy record"
        end
    end

    local bosses = base.bosses
    local prev = bosses[id]
    if prev == nil then
        local count = 0
        for _ in pairs(bosses) do
            count = count + 1
        end
        if count >= M.MAX_BOSS_ENTRIES then
            return nil, "too many boss entries"
        end
        prev = 0
    end

    local next_count = prev + 1
    if next_count > M.MAX_INT then
        next_count = M.MAX_INT
    end
    bosses[id] = next_count
    return base
end

return M
