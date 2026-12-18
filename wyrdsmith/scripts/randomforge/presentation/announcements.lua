-- wyrdsmith_announcements transport/display v1 (isolated stage module).
-- Source shard relays once to peers; receivers deliver locally. Handles are userdata.
local M = {}
local Language = require("randomforge/language")
local G, NS = rawget(_G, "GLOBAL") or _G, "wyrdsmith_announcements"
local PROTOCOL, QUALITY, MAX_PAYLOAD, MAX_ID = 1, 8, 1024, 160
local TTL, CACHE_MAX, QMAX, QBYTES = 120, 512, 128, 65536
local INTERVAL, PLAYER_WAIT, DAY_MAX = 0.5, 2, 2147483647
local env, initialized
local reg_client, reg_shard = false, false
local Rules, History
local generation, hooked_world = 0, nil
local client_cache, shard_cache = { map = {}, n = 0 }, { map = {}, n = 0 }
local queue, qbytes, flush_task, wait_since = {}, 0, nil, nil
local seq, boot_prefix = 0, nil
local diags = {}
local ensure_world, on_client, on_shard, flush
local function is_num(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end
local function is_int(v, lo, hi)
    return is_num(v) and v == math.floor(v) and v >= lo and v <= hi
end
local function text(v, fallback)
    local ok, s = pcall(tostring, v)
    if ok and type(s) == "string" and s ~= "" then
        return s
    end
    return fallback or "?"
end
local function diag(msg)
    local s = text(msg, "(unprintable diagnostic)")
    if #s > 160 then
        s = string.sub(s, 1, 160)
    end
    diags[#diags + 1] = s
    if #diags > 64 then
        table.remove(diags, 1)
    end
    local pr = rawget(G, "print")
    if type(pr) == "function" then
        pcall(pr, "[wyrdsmith_announcements] " .. s)
    end
end
local function now_seconds()
    local o = rawget(G, "os")
    if type(o) == "table" and type(o.time) == "function" then
        local ok, v = pcall(o.time)
        if ok and is_num(v) then
            return v
        end
    end
    return 0
end
local function real_ms()
    local f = rawget(G, "GetTimeReal")
    if type(f) == "function" then
        local ok, v = pcall(f)
        if ok and is_num(v) then
            return math.floor(v)
        end
    end
    return math.floor(now_seconds() * 1000)
end
local function deps()
    if Rules == nil then
        local ok, r = pcall(require, "randomforge/equipment/quality_rules")
        Rules = (ok and type(r) == "table") and r or { supported = {} }
    end
    if History == nil then
        local ok, h = pcall(require, "randomforge/history/history_data")
        History = (ok and type(h) == "table") and h or {}
    end
end
-- Read a member from a table or a userdata handle. Never writes it.
local function method(obj, name)
    local t = type(obj)
    if t ~= "table" and t ~= "userdata" then
        return nil
    end
    local ok, f = pcall(function()
        return obj[name]
    end)
    if not ok or type(f) ~= "function" then
        return nil
    end
    return f
end
local function call(obj, name, ...)
    local f = method(obj, name)
    if f == nil then
        return nil
    end
    local ok, v = pcall(f, obj, ...)
    if ok then
        return v
    end
    return nil
end
-- Cut at a UTF-8 boundary so a clipped component never ends mid-sequence.
local function clip(s, max)
    if type(s) ~= "string" then
        return ""
    end
    if #s <= max then
        return s
    end
    local cut = max
    while cut > 0 do
        local b = string.byte(s, cut + 1)
        if b == nil or b < 0x80 or b > 0xBF then
            break
        end
        cut = cut - 1
    end
    return string.sub(s, 1, cut)
end
-- Invisible code points are stripped from names only; History.SanitizeName
-- already guarantees strict UTF-8, so plain byte sequences are enough.
local DROP = {
    "\194\173",
    "\217\156",
    "\239\187\191",
    "\226\128[\139-\143]",
    "\226\128[\170-\174]",
    "\226\129[\160-\164]",
    "\226\129[\166-\169]",
    "\239\191[\185-\187]",
}
local BREAK = { "\226\128[\168-\169]", "\194\133" }
local SEPARATOR = { "\239\189\156", "|", "\227\128\144", "\227\128\145", "\227\128\140", "\227\128\141" }
local function gsub_all(s, list, repl)
    for i = 1, #list do
        s = s:gsub(list[i], repl)
    end
    return s
end
local function safe_name(raw)
    local base, s = History and History.SanitizeName, nil
    if type(base) == "function" then
        local ok, v = pcall(base, raw)
        s = ok and v or nil
    elseif type(raw) == "string" then
        s = raw:gsub("[%z\1-\31\127]+", " "):gsub("^%s+", ""):gsub("%s+$", "")
        if s == "" then
            s = nil
        end
    end
    if type(s) ~= "string" or s == "" then
        return nil
    end
    s = gsub_all(s, DROP, "")
    s = gsub_all(s, BREAK, " ")
    s = s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if s == "" then
        return nil
    end
    return clip(s, 192)
end
-- Display only: announcement separators become spaces. Relay payloads and
-- history records keep the stored name untouched.
local function display_name(name)
    local s = gsub_all(name, SEPARATOR, " ")
    s = s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if s == "" then
        return Language.Text("未记录", "Not recorded")
    end
    return s
end
local function item_name(prefab)
    local strings = rawget(G, "STRINGS")
    local names = type(strings) == "table" and strings.NAMES or nil
    local n = type(names) == "table" and names[string.upper(prefab)] or nil
    if type(n) == "string" and #n > 0 then
        return n
    end
    return prefab
end
local SEASON_LABELS = { spring = "春", summer = "夏", autumn = "秋", winter = "冬" }
local ENGLISH_SEASONS = { spring = "Spring", summer = "Summer", autumn = "Autumn", winter = "Winter" }

function M.Format(rec)
    if rec.terminal then
        return string.format(
            Language.Text("终局锻造「%s」｜逆天·强度%d", "Terminal Forge: %s (Ultimate · Strength %d)"),
            item_name(rec.prefab),
            rec.strength
        )
    end
    local name = rec.forger and display_name(rec.forger) or Language.Text("未记录", "Not recorded")
    if Language.IsEnglish() then
        deps()
        local day = rec.day and string.format("Day %d", rec.day) or "Day not recorded"
        local season = ENGLISH_SEASONS[rec.season]
        if season ~= nil and rec.day ~= nil then
            day = season .. " · " .. day
        end
        return string.format(
            "%s · %s forged %s %s (Strength %d)",
            day,
            name,
            Rules.QualityName(QUALITY),
            item_name(rec.prefab),
            rec.strength
        )
    end
    local season = SEASON_LABELS[rec.season]
    local day = rec.day and string.format("%d天", rec.day) or "未记录"
    if season ~= nil and rec.day ~= nil then
        day = season .. "." .. day
    end
    return string.format(
        "「%s」熔尽世间铁，方得此间锋「%s」｜逆天·强度%d｜所有者：%s",
        day,
        item_name(rec.prefab),
        rec.strength,
        name
    )
end
local function get_json()
    local j = rawget(G, "json")
    if type(j) == "table" and type(j.encode) == "function" and type(j.decode) == "function" then
        return j
    end
    local ok, m = pcall(require, "json")
    if ok and type(m) == "table" and type(m.encode) == "function" and type(m.decode) == "function" then
        return m
    end
    return nil
end
-- One implementation of the public fields, shared by snapshot validation
-- and relay decoding so the two rule sets cannot drift apart.
local function common_fields(src)
    local prefab = src.prefab
    if type(prefab) ~= "string" or #prefab < 1 or #prefab > 64 then
        return nil, "prefab"
    end
    deps()
    if type(Rules.supported) ~= "table" or Rules.supported[prefab] ~= true then
        return nil, "unsupported"
    end
    if src.quality ~= QUALITY then
        return nil, "quality"
    end
    if not is_int(src.strength, 0, 10) then
        return nil, "strength"
    end
    if src.terminal ~= nil then
        if src.terminal ~= true or src.strength ~= 10 then
            return nil, "terminal"
        end
        return { prefab = prefab, quality = QUALITY, strength = src.strength, terminal = true }
    end
    local forger = src.forger
    if forger ~= nil then
        if type(forger) ~= "string" then
            return nil, "forger"
        end
        forger = safe_name(forger)
    end
    local day = src.day
    if day ~= nil and not is_int(day, 1, DAY_MAX) then
        return nil, "day"
    end
    local season = SEASON_LABELS[src.season] ~= nil and src.season or nil
    return { prefab = prefab, quality = QUALITY, strength = src.strength, forger = forger, day = day, season = season }
end
function M.Validate(snapshot)
    if type(snapshot) ~= "table" then
        return nil, "snapshot"
    end
    return common_fields(snapshot)
end
local function decode_payload(raw)
    if type(raw) ~= "string" or #raw == 0 or #raw > MAX_PAYLOAD then
        return nil, "payload"
    end
    local j = get_json()
    if j == nil then
        return nil, "json"
    end
    local ok, obj = pcall(j.decode, raw)
    if not ok or type(obj) ~= "table" then
        return nil, "decode"
    end
    if obj.protocol ~= PROTOCOL then
        return nil, "protocol"
    end
    local id, origin = obj.id, obj.origin
    if type(id) ~= "string" or #id < 1 or #id > MAX_ID or id:find("%c") then
        return nil, "id"
    end
    if type(origin) ~= "string" or #origin < 1 or #origin > 64 or origin:find("%c") then
        return nil, "origin"
    end
    local rec, reason = common_fields(obj)
    if rec == nil then
        return nil, reason
    end
    rec.id, rec.origin, rec.raw = id, origin, raw
    return rec
end
-- Same id + same body is ignored; same id + different body is rejected with a
-- diagnostic. TTL and the 512 cap keep memory bounded.
local function cache_note(cache, rec, label)
    local now, e = now_seconds(), cache.map[rec.id]
    if e ~= nil and now - e.t <= TTL then
        if e.body == rec.raw then
            return "dup"
        end
        diag(label .. " id conflict")
        return "conflict"
    end
    if e == nil and cache.n >= CACHE_MAX then
        local oldest_id, oldest_t
        for id, item in pairs(cache.map) do
            if now - item.t > TTL then
                cache.map[id] = nil
                cache.n = cache.n - 1
            elseif oldest_t == nil or item.t < oldest_t then
                oldest_id, oldest_t = id, item.t
            end
        end
        if cache.n >= CACHE_MAX and oldest_id ~= nil then
            cache.map[oldest_id] = nil
            cache.n = cache.n - 1
        end
    end
    if e == nil then
        cache.n = cache.n + 1
    end
    cache.map[rec.id] = { t = now, body = rec.raw }
    return "new"
end
local function shard_id()
    local s = call(rawget(G, "TheShard"), "GetShardId")
    if s == nil then
        return nil
    end
    s = text(s, "")
    if s == "" then
        return nil
    end
    return s
end
local function session_id()
    local v = call(rawget(G, "TheNet"), "GetSessionIdentifier")
    if v == nil then
        return ""
    end
    return text(v, "")
end
local function net_flag(name)
    return call(rawget(G, "TheNet"), name)
end
-- Native has no UUID. Components are limited separately so tail entropy is not
-- cut, and the process sequence sits in front of the boot key. Not persisted.
local function boot_key()
    if boot_prefix then
        return boot_prefix
    end
    local addr = text({}, ""):gsub("^table:%s*", ""):gsub("%s", "")
    boot_prefix = clip(session_id(), 24)
        .. "-"
        .. clip(text(math.floor(now_seconds()), "0"), 12)
        .. "-"
        .. clip(text(real_ms(), "0"), 14)
        .. "-"
        .. clip(addr, 16)
    return boot_prefix
end
local function new_id(origin)
    seq = seq + 1
    return clip(origin, 32) .. "-" .. string.format("%06d", seq) .. "-" .. boot_key()
end
local function is_server()
    local w = rawget(G, "TheWorld")
    local t = type(w)
    if t ~= "table" and t ~= "userdata" then
        return false
    end
    local ok, v = pcall(function()
        return w.ismastersim
    end)
    return ok and v == true
end
local function connected_shards()
    local f = rawget(G, "Shard_GetConnectedShards")
    if type(f) ~= "function" then
        return nil
    end
    local ok, list = pcall(f)
    if ok and type(list) == "table" then
        return list
    end
    return nil
end
local function is_connected(sid)
    local list = connected_shards()
    if list == nil then
        return false
    end
    for k in pairs(list) do
        if text(k, "") == sid then
            return true
        end
    end
    return false
end
local function rpc_id(getter_name, rpc_name)
    if env == nil then
        return nil
    end
    local getter = env[getter_name]
    if type(getter) ~= "function" then
        return nil
    end
    local ok, v = pcall(getter, NS, rpc_name)
    if ok then
        return v
    end
    return nil
end
local function display_now(line)
    if net_flag("IsDedicated") == true then
        return false
    end
    local f = rawget(G, "Networking_Announcement")
    if type(f) ~= "function" then
        diag("no announcement ui")
        return false
    end
    local ok, err = pcall(f, line, nil, "default")
    if not ok then
        diag("announcement error: " .. text(err))
        return false
    end
    return true
end
local function cancel_task(t)
    local f = method(t, "Cancel")
    if f ~= nil then
        pcall(f, t)
    end
end
local function schedule(delay, fn)
    local w = rawget(G, "TheWorld")
    local f = method(w, "DoTaskInTime")
    if f == nil then
        return nil
    end
    local ok, t = pcall(f, w, delay, fn)
    if ok then
        return t
    end
    return nil
end
local function schedule_flush(delay)
    if flush_task ~= nil then
        return
    end
    local gen = generation
    flush_task = schedule(delay, function()
        flush_task = nil
        if gen ~= generation then
            return
        end
        flush()
    end)
end
flush = function()
    if #queue == 0 then
        return
    end
    if net_flag("IsDedicated") == true then
        queue, qbytes, wait_since = {}, 0, nil
        return
    end
    if rawget(G, "ThePlayer") == nil then
        local now = now_seconds()
        wait_since = wait_since or now
        if now - wait_since < PLAYER_WAIT then
            schedule_flush(0.25)
            return
        end
        diag("expired " .. #queue .. " waiting for ThePlayer")
        queue, qbytes, wait_since = {}, 0, nil
        return
    end
    wait_since = nil
    local item = table.remove(queue, 1)
    if item ~= nil then
        qbytes = qbytes - #item.text
        if item.session ~= session_id() then
            diag("discard queued item after session change")
        else
            display_now(item.text)
        end
    end
    if #queue > 0 then
        schedule_flush(INTERVAL)
    end
end
-- Overflow never silently drops an event: the oldest queued line is shown at
-- once to make room, and every event still reaches the announcement path once.
local function enqueue(line)
    if #line > QBYTES then
        diag("announcement text too large")
        return
    end
    while #queue >= QMAX or qbytes + #line > QBYTES do
        local old = table.remove(queue, 1)
        if old == nil then
            break
        end
        qbytes = qbytes - #old.text
        diag("queue overload; showing oldest synchronously")
        if old.session == session_id() then
            display_now(old.text)
        end
    end
    queue[#queue + 1] = { text = line, at = now_seconds(), session = session_id() }
    qbytes = qbytes + #line
    schedule_flush(INTERVAL)
end
local function deliver(raw)
    local players = rawget(G, "AllPlayers")
    if type(players) ~= "table" then
        diag("no AllPlayers")
        return 0
    end
    local dedicated = net_flag("IsDedicated") == true
    local host = net_flag("GetUserID")
    local host_s = host ~= nil and text(host, "") or nil
    local rpc, sent = rpc_id("GetClientModRPC", "announce"), 0
    for i = 1, #players do
        local p = players[i]
        local okp, uid = pcall(function()
            return p and p.userid
        end)
        if not okp or uid == nil or uid == "" then
            diag("skip player without userid")
        else
            uid = text(uid, "")
            if not dedicated and host_s ~= nil and host_s == uid then
                local lok, lerr = pcall(on_client, raw) -- host shares this process
                if lok then
                    sent = sent + 1
                else
                    diag("local receive failed: " .. text(lerr))
                end
            elseif rpc == nil then
                diag("missing client rpc")
            else
                local ok, err = pcall(env.SendModRPCToClient, rpc, uid, raw)
                if ok then
                    sent = sent + 1
                else
                    diag("client send failed: " .. text(err))
                end
            end
        end
    end
    return sent
end
-- Native fires onremove on the world itself; worldonremove is not emitted.
-- The callback captures its own world so a dying world cannot reset a new one.
ensure_world = function()
    local w = rawget(G, "TheWorld")
    local t = type(w)
    if t ~= "table" and t ~= "userdata" then
        return
    end
    if w == hooked_world then
        return
    end
    local listen = method(w, "ListenForEvent")
    if listen == nil then
        return
    end
    local function removed()
        if rawget(G, "TheWorld") == w then
            M.Reset()
        end
    end
    if pcall(listen, w, "onremove", removed) then
        hooked_world = w
    end
end
-- Receiving shards check the native sender id and the connected set, then
-- deliver locally. No shard send is allowed in this callback.
local function shard_impl(sender, raw)
    if not initialized then
        return
    end
    ensure_world()
    local rec, reason = decode_payload(raw)
    if rec == nil then
        diag("shard reject: " .. text(reason))
        return
    end
    local s = sender ~= nil and text(sender, "") or ""
    if s == "" or s ~= rec.origin then
        diag("shard origin mismatch")
        return
    end
    if not is_connected(s) then
        diag("shard sender not connected: " .. s)
        return
    end
    if cache_note(shard_cache, rec, "shard") ~= "new" then
        return
    end
    pcall(deliver, rec.raw)
end
on_shard = function(sender, raw)
    local ok, err = pcall(shard_impl, sender, raw)
    if not ok then
        diag("shard handler error: " .. text(err))
    end
end
local function client_impl(raw)
    if not initialized then
        return
    end
    if net_flag("IsDedicated") == true then
        diag("client receive ignored on dedicated server")
        return
    end
    ensure_world()
    local rec, reason = decode_payload(raw)
    if rec == nil then
        diag("client reject: " .. text(reason))
        return
    end
    if cache_note(client_cache, rec, "client") ~= "new" then
        return
    end
    enqueue(M.Format(rec))
end
on_client = function(raw)
    local ok, err = pcall(client_impl, raw)
    if not ok then
        diag("client handler error: " .. text(err))
    end
end
-- Registration is tracked per handler: a half-registered Init can be retried
-- and only the missing handler is added, never a duplicate.
function M.Init(e)
    if initialized then
        return true
    end
    if type(e) ~= "table" then
        return false, "env"
    end
    local required = {
        "AddClientModRPCHandler",
        "AddShardModRPCHandler",
        "GetClientModRPC",
        "GetShardModRPC",
        "SendModRPCToClient",
        "SendModRPCToShard",
    }
    for i = 1, #required do
        if type(e[required[i]]) ~= "function" then
            return false, "env:" .. required[i]
        end
    end
    if e ~= env then
        env = e
        reg_client, reg_shard = false, false
    end
    if not reg_client then
        if not pcall(e.AddClientModRPCHandler, NS, "announce", on_client) then
            diag("client handler registration failed")
            return false, "register"
        end
        reg_client = true
    end
    if not reg_shard then
        if not pcall(e.AddShardModRPCHandler, NS, "relay", on_shard) then
            diag("shard handler registration failed")
            return false, "register"
        end
        reg_shard = true
    end
    initialized = true
    ensure_world()
    return true
end
local function publish_impl(snapshot)
    if not initialized then
        return false, "not initialized"
    end
    if not is_server() then
        return false, "not server"
    end
    local rec, reason = M.Validate(snapshot)
    if rec == nil then
        diag("publish reject: " .. text(reason))
        return false, reason
    end
    local j = get_json()
    if j == nil then
        diag("json unavailable")
        return false, "json"
    end
    local origin = shard_id()
    if origin == nil then
        diag("shard id unavailable")
        return false, "shard id"
    end
    origin = clip(origin, 64)
    local obj = {
        protocol = PROTOCOL,
        id = new_id(origin),
        origin = origin,
        prefab = rec.prefab,
        quality = QUALITY,
        strength = rec.strength,
        terminal = rec.terminal,
    }
    if rec.forger ~= nil then
        obj.forger = rec.forger
    end
    if rec.day ~= nil then
        obj.day = rec.day
    end
    if rec.season ~= nil then
        obj.season = rec.season
    end
    local ok, raw = pcall(j.encode, obj)
    if not ok or type(raw) ~= "string" or #raw > MAX_PAYLOAD then
        diag("payload encode failed")
        return false, "encode"
    end
    ensure_world()
    pcall(deliver, raw) -- local submission only, not a fan-out count
    local list = connected_shards()
    if list == nil then
        diag("connected shards unavailable")
    else
        local rpc = rpc_id("GetShardModRPC", "relay")
        for key in pairs(list) do
            local sid = text(key, "")
            if sid ~= "" and sid ~= origin then
                if rpc == nil then
                    diag("missing shard rpc")
                else
                    local ok2, err = pcall(env.SendModRPCToShard, rpc, sid, raw)
                    if not ok2 then
                        diag("shard send failed: " .. text(err))
                    end
                end
            end
        end
    end
    return "accepted"
end
function M.Publish(snapshot)
    local ok, a, b = pcall(publish_impl, snapshot)
    if not ok then
        diag("publish error: " .. text(a))
        return false, "internal"
    end
    return a, b
end
-- Clears transport state only; the world hook stays registered so Reset can
-- never install a second listener on the same world.
function M.Reset()
    generation = generation + 1
    cancel_task(flush_task)
    flush_task, queue, qbytes, wait_since = nil, {}, 0, nil
    client_cache, shard_cache = { map = {}, n = 0 }, { map = {}, n = 0 }
    return true
end
function M.Diagnostics()
    local out = {}
    for i = 1, #diags do
        out[i] = diags[i]
    end
    return out
end
return M
