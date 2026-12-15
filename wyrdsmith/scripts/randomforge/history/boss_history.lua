local Catalog = require("randomforge/history/boss_catalog")
local M = {}
local scopes, source_stack, transitions, summon_stack = {}, {}, {}, {}
local active = {}
local unpack = unpack
local function pack(...)
    return { n = select("#", ...), ... }
end
local function valid(item)
    if not item or not item:IsValid() then
        return false
    end
    local id = item.components.rf_identity
    local a = require("randomforge/equipment/quality_rules").Adapter(item.prefab)
    return id ~= nil and id:IsAssigned() and not id:IsQuarantined() and (a == "weapon" or a == "hybrid")
end
-- A weapon counts when it contributed at least 10% of the session's total
-- maximum health. The epsilon only absorbs float noise at the exact boundary.
function M.CountsForHistory(damage, total)
    if type(damage) ~= "number" or type(total) ~= "number" or damage ~= damage or total ~= total then
        return false
    end
    if damage < 0 or total <= 0 or damage == math.huge or total == math.huge then
        return false
    end
    return damage - total * 0.1 >= -math.max(1, total) * 1e-10
end
function M.WithSource(item, fn, ...)
    source_stack[#source_stack + 1] = { item = item }
    local r = pack(pcall(fn, ...))
    source_stack[#source_stack] = nil
    if not r[1] then
        error(r[2], 0)
    end
    return unpack(r, 2, r.n)
end
local function successor(item)
    while item and item._rf_history_successor do
        item = item._rf_history_successor
    end
    return item
end
local function source(attacker, weapon)
    if valid(weapon) then
        return weapon
    end
    if attacker and valid(attacker._rf_history_source) then
        return attacker._rf_history_source
    end
    -- The triggering strike can break its weapon before a secondary effect lands.
    local frame = source_stack[#source_stack]
    local current = frame and successor(frame.item)
    if current and current.AddForgeBoss and (current.IsValid == nil or current:IsValid()) then
        return current
    end
    return valid(current) and current or nil
end
function M.WithHealthSource(target, attacker, item, fn, ...)
    if target._rf_boss_installed ~= true then
        return fn(...)
    end
    scopes[#scopes + 1] = { boss = target, attacker = attacker, item = successor(item) }
    local results = pack(pcall(fn, ...))
    scopes[#scopes] = nil
    if not results[1] then
        error(results[2], 0)
    end
    return unpack(results, 2, results.n)
end

local function award(s, total)
    for item, damage in pairs(s.damage) do
        if M.CountsForHistory(damage, total) then
            if item.AddForgeBoss then
                item:AddForgeBoss(s.id)
            elseif valid(item) then
                local history = item.components.rf_history
                if history then
                    history:AddBoss(s.id)
                end
            end
        end
    end
end
local function ascension_api()
    local api = rawget(_G, "ASCENSION_ENCOUNTER_API")
    return type(api) == "table" and api.version == 1 and type(api.GetEncounter) == "function" and api or nil
end
function M.InstallWorld(world)
    if not world.ismastersim then
        return
    end
    local encounters = {}
    local function encounter_id(event)
        if
            ascension_api()
            and type(event) == "table"
            and event.version == 1
            and event.kind == "shadow_chess"
            and type(event.encounter_id) == "string"
            and event.encounter_id ~= ""
        then
            return event.encounter_id
        end
    end
    world:ListenForEvent("ascension_encounter_damage", function(_, event)
        local id = encounter_id(event)
        local frame = scopes[#scopes]
        if not id or encounters[id] == false or not frame or not frame.item or frame.boss ~= event.target then
            return
        end
        if event.afflicter ~= nil and event.afflicter ~= frame.attacker then
            return
        end
        local damage = event.base_hp
        if type(damage) ~= "number" or not (damage > 0 and damage < math.huge) then
            return
        end
        local session = encounters[id]
        if not session then
            session = { id = "shadowchess", damage = setmetatable({}, { __mode = "k" }) }
            active[session] = true
            encounters[id] = session
        end
        local item = successor(frame.item)
        session.damage[item] = (session.damage[item] or 0) + damage
    end)
    world:ListenForEvent("ascension_encounter_ended", function(_, event)
        local id = encounter_id(event)
        if not id or event.result ~= "victory" and event.result ~= "cancelled" then
            return
        end
        local session = encounters[id]
        encounters[id] = false
        if not session then
            return
        end
        active[session] = nil
        if event.result == "victory" then
            award(session, event.total_budget)
        end
    end)
    world:ListenForEvent("onremove", function()
        for _, session in pairs(encounters) do
            if session then
                active[session] = nil
            end
        end
    end)
end
local function anytarget(s)
    for inst in pairs(s.members) do
        if
            inst:IsValid()
            and not inst:IsInLimbo()
            and inst.components.health
            and not inst.components.health:IsDead()
            and inst.components.health.currenthealth > (inst.components.health.minhealth or 0)
        then
            local c = inst.components.combat
            local t = c and c.target
            if t and t:IsValid() and not t:IsInLimbo() and not t:HasTag("playerghost") then
                return true
            end
        end
    end
    return false
end
local function clear(s)
    if s.closed then
        return
    end
    s.closed = true
    s.damage = {}
    active[s] = nil
    if s.task then
        s.task:Cancel()
        s.task = nil
    end
    for inst in pairs(s.members) do
        if inst._rf_boss_session == s then
            inst._rf_boss_session = nil
        end
    end
end
local function maximum(inst)
    return inst.components.health:GetMaxWithPenalty()
end
local function touch(s, inst)
    local p = Catalog.profiles[inst.prefab]
    local part = Catalog.Part(inst, p)
    s.parts[part] = math.max(s.parts[part] or 0, maximum(inst))
    s.last = GetTime()
    s.members[inst] = true
    inst._rf_boss_session = s
    local h = inst.components.health
    s.waiting = h.currenthealth <= (h.minhealth or 0)
end
local function fresh(inst, p)
    local s = {
        id = p.id,
        parts = Catalog.InitialParts(p, maximum(inst)),
        members = {},
        defeated = {},
        damage = setmetatable({}, { __mode = "k" }),
        last = GetTime(),
        closed = false,
    }
    active[s] = true
    touch(s, inst)
    s.task = TheWorld:DoPeriodicTask(1, function()
        if s.closed then
            return
        end
        local alive = false
        for member in pairs(s.members) do
            if member:IsValid() and not member:IsInLimbo() then
                alive = true
            end
        end
        if not alive or not s.waiting and not anytarget(s) and GetTime() - s.last >= 30 then
            clear(s)
        end
    end)
    return s
end
local function uses_ascension_chess(inst, p)
    if p.cohort ~= "chess" then
        return false
    end
    local api = ascension_api()
    local row = api and api.GetEncounter(inst)
    if row and row.managed then
        return true
    end
    -- RC4 attaches this role in its prefab post-init. Its recalled pieces use the
    -- same prefabs as the original three, and native death cannot settle the fight.
    return inst._asc_chess_role == p.part
end
local function ensure(inst)
    local p = Catalog.profiles[inst.prefab]
    if uses_ascension_chess(inst, p) then
        return nil
    end
    local s = inst._rf_boss_session
    if s and not s.closed then
        touch(s, inst)
        return s
    end
    if p.cohort == "twins" then
        return nil
    end -- only an actual manager can bind twins
    if p.cohort == "chess" then
        local x, y, z = inst.Transform:GetWorldPosition()
        local others = TheSim:FindEntities(x, y, z, 40, { "shadowchesspiece" })
        for _, other in ipairs(others) do
            local old = other._rf_boss_session
            if old and not old.closed and old.id == p.id and old.members[inst] then
                s = old
                break
            end
        end
        s = s or fresh(inst, p)
        local chosen = {}
        for member in pairs(s.members) do
            chosen[member.prefab] = member
        end
        table.sort(others, function(a, b)
            return inst:GetDistanceSqToInst(a) < inst:GetDistanceSqToInst(b)
        end)
        for _, other in ipairs(others) do
            local op = Catalog.profiles[other.prefab]
            if
                op
                and op.id == p.id
                and not uses_ascension_chess(other, op)
                and not chosen[other.prefab]
                and not other.components.health:IsDead()
                and (not other._rf_boss_session or other._rf_boss_session == s)
            then
                chosen[other.prefab] = other
                touch(s, other)
            end
        end
        return s
    end
    return fresh(inst, p)
end
local function finish(inst, replayed_defeat)
    local s = inst._rf_boss_session
    local p = Catalog.profiles[inst.prefab]
    if not s or s.closed then
        return
    end
    if uses_ascension_chess(inst, p) then
        clear(s)
        return
    end
    if (inst.prefab == "daywalker" or inst.prefab == "daywalker2") and not inst.defeated and not replayed_defeat then
        if inst.prefab == "daywalker2" and inst._asc_dw2_m7 then
            return
        end
        clear(s)
        return
    end
    if not Catalog.Final(inst, p) then
        s.waiting = true
        s.last = GetTime()
        return
    end
    if p.cohort then
        s.defeated[p.part] = true
        local needed = p.cohort == "twins" and { "twin1", "twin2" } or { "rook", "knight", "bishop" }
        for _, part in ipairs(needed) do
            if not s.defeated[part] then
                return
            end
        end
    end
    local total = 0
    for _, hp in pairs(s.parts) do
        total = total + hp
    end
    award(s, total)
    clear(s)
end
local function deferfinish(inst, replayed_defeat)
    inst:DoTaskInTime(0, function()
        if inst:IsValid() then
            finish(inst, replayed_defeat)
        end
    end)
end
function M.BindGroup(manager)
    local tracker = manager.components.entitytracker
    if not tracker then
        return
    end
    local first = tracker:GetEntity("twin1")
    local second = tracker:GetEntity("twin2")
    local survivor = first or second
    if not survivor then
        return
    end
    local s = first and first._rf_boss_session or second and second._rf_boss_session
    if not s or s.closed then
        s = fresh(survivor, Catalog.profiles[survivor.prefab])
    end
    if first then
        touch(s, first)
    else
        s.defeated.twin1 = true
    end
    if second then
        touch(s, second)
    else
        s.defeated.twin2 = true
    end
end
function M.InstallManager(inst)
    local push = inst.PushEvent
    inst.PushEvent = function(self, event, ...)
        local r = pack(push(self, event, ...))
        if event == "arrive" or event == "flyback" then
            M.BindGroup(self)
        elseif event == "leave" or event == "enterlimbo" then
            local tracker = self.components.entitytracker
            local first = tracker and tracker:GetEntity("twin1")
            if first and first._rf_boss_session then
                clear(first._rf_boss_session)
            end
        end
        return unpack(r, 1, r.n)
    end
    local original = inst.OnLoadPostPass
    inst.OnLoadPostPass = function(...)
        local r = original and pack(original(...)) or { n = 0 }
        M.BindGroup(inst)
        return unpack(r, 1, r.n)
    end
end
function M.InstallBoss(inst)
    local p = Catalog.profiles[inst.prefab]
    local combat, health = inst.components.combat, inst.components.health
    if not p or not combat or not health or inst._rf_boss_health == health and inst._rf_boss_combat == combat then
        return
    end
    inst._rf_boss_installed = true
    inst._rf_boss_health = health
    inst._rf_boss_combat = combat
    --759671 routes DoAttack/DoAreaAttack/reflection through GetAttacked_Internal;
    --GetAttacked only delegates to it. Wrap the direct entry when present and
    --otherwise the 756039 entry; wrapping both would count the same hit twice.
    local entry = type(combat.GetAttacked_Internal) == "function" and "GetAttacked_Internal" or "GetAttacked"
    local original = combat[entry]
    combat[entry] = function(component, attacker, damage, weapon, ...)
        local frame = { boss = inst, attacker = attacker, item = source(attacker, weapon) }
        scopes[#scopes + 1] = frame
        local r = pack(pcall(original, component, attacker, damage, weapon, ...))
        scopes[#scopes] = nil
        if not r[1] then
            error(r[2], 0)
        end
        return unpack(r, 2, r.n)
    end
    local setval = health.SetVal
    health.SetVal = function(component, val, ...)
        local old = component.currenthealth
        local cap = component:GetMaxWithPenalty()
        local requested = type(val) == "number"
                and old - math.max(math.min(component.minhealth or 0, cap), math.min(val, cap))
            or 0
        local frame = scopes[#scopes]
        local replayed_defeat = inst.prefab == "daywalker2" and inst._asc_dw2_m7_replay_death
        local r = pack(setval(component, val, ...))
        -- A downstream health hook can clamp or cancel the hit. Bound the credit by
        -- this write so an extra scripted reduction cannot be charged to the weapon.
        local loss = math.min(requested, old - component.currenthealth)
        if replayed_defeat or component:GetMaxWithPenalty() ~= cap then
            loss = 0
        end
        local pending = inst._rf_boss_session
        if p.capture and pending and component.currenthealth > (component.minhealth or 0) then
            pending.waiting = false
        end
        if frame and frame.boss == inst and loss > 0 then
            local s = ensure(inst)
            if s then
                if frame.item then
                    s.damage[frame.item] = (s.damage[frame.item] or 0) + loss
                end
                s.last = GetTime()
            end
        elseif type(val) == "number" and val >= cap and old < cap and component.currenthealth >= cap then
            local s = inst._rf_boss_session
            local growing = s and p.cohort == "chess" and cap > (s.parts[p.part] or 0)
            if s and not s.waiting and not growing and not anytarget(s) then
                clear(s)
            end
        end
        return unpack(r, 1, r.n)
    end
    local setcurrent = health.SetCurrentHealth
    health.SetCurrentHealth = function(component, ...)
        local old = component.currenthealth
        local r = pack(setcurrent(component, ...))
        local s = inst._rf_boss_session
        if p.capture and s and component.currenthealth > (component.minhealth or 0) then
            s.waiting = false
        end
        if
            s
            and not s.waiting
            and old < component:GetMaxWithPenalty()
            and component.currenthealth >= component:GetMaxWithPenalty()
            and not anytarget(s)
        then
            clear(s)
        end
        return unpack(r, 1, r.n)
    end
    if not inst._rf_boss_events then
        inst._rf_boss_events = true
        inst:ListenForEvent(p.minhealth and "minhealth" or "death", function()
            if inst.prefab == "daywalker2" and inst._asc_dw2_m7_replay_death then
                return
            end
            if p.capture then
                local s = inst._rf_boss_session
                if s then
                    s.waiting = true
                    s.last = GetTime()
                end
            else
                deferfinish(inst)
            end
        end)
        if inst.prefab == "daywalker2" then
            inst:ListenForEvent("death", function()
                if inst._asc_dw2_m7_replay_death then
                    deferfinish(inst, true)
                end
            end)
        end
        inst:ListenForEvent("droppedtarget", function()
            inst:DoTaskInTime(0, function()
                local s = inst._rf_boss_session
                local current = inst.components.health
                if
                    s
                    and current
                    and not s.waiting
                    and not anytarget(s)
                    and current.currenthealth > (current.minhealth or 0)
                then
                    clear(s)
                end
            end)
        end)
        inst:ListenForEvent("enterlimbo", function()
            local s = inst._rf_boss_session
            if s then
                clear(s)
            end
        end)
    end
    if p.capture then
        local go = inst.sg.GoToState
        inst.sg.GoToState = function(sg, state, ...)
            local r = pack(go(sg, state, ...))
            if state == "captured" then
                deferfinish(inst)
            end
            return unpack(r, 1, r.n)
        end
    end
    if p.nextphase then
        local push = inst.PushEvent
        inst.PushEvent = function(self, event, ...)
            if event ~= "phasetransition" then
                return push(self, event, ...)
            end
            local frame = { session = self._rf_boss_session, next = p.nextphase }
            transitions[#transitions + 1] = frame
            local r = pack(pcall(push, self, event, ...))
            transitions[#transitions] = nil
            if not r[1] then
                error(r[2], 0)
            end
            return unpack(r, 2, r.n)
        end
    end
    local transition = transitions[#transitions]
    if transition and transition.next == inst.prefab and transition.session and not transition.session.closed then
        touch(transition.session, inst)
    end
end
function M.Install(inst)
    M.InstallBoss(inst)
    if inst._rf_boss_dynamic then
        return
    end
    inst._rf_boss_dynamic = true
    local methods = inst.prefab == "antlion" and { "StartCombat", "StopCombat" }
        or inst.prefab == "wagboss_robot" and { "ConfigureHostile", "ConfigureFriendly", "ConfigureOff" }
        or {}
    for _, name in ipairs(methods) do
        local original = inst[name]
        if original then
            inst[name] = function(self, ...)
                local old = self.components.health
                local r = pack(original(self, ...))
                if old ~= self.components.health then
                    local s = self._rf_boss_session
                    if s then
                        clear(s)
                    end
                end
                M.InstallBoss(self)
                return unpack(r, 1, r.n)
            end
        end
    end
end
function M.OnTentacle(inst)
    local item = summon_stack[#summon_stack]
    if item and item.prefab == "ruins_bat" and valid(item) then
        inst._rf_history_source = item
    end
end
function M.TransferWeapon(old, new)
    if old == new then
        return
    end
    old._rf_history_successor = new
    for s in pairs(active) do
        if s.damage[old] then
            s.damage[new] = (s.damage[new] or 0) + s.damage[old]
            s.damage[old] = nil
        end
    end
end
function M.InstallWeapon(inst)
    local weapon = inst.components.weapon
    if not weapon or weapon._rf_history_wrapped then
        return
    end
    weapon._rf_history_wrapped = true
    local original = weapon.OnAttack
    weapon.OnAttack = function(component, ...)
        if valid(inst) and inst.components.weapon == component then
            summon_stack[#summon_stack + 1] = inst
            local r = pack(pcall(original, component, ...))
            summon_stack[#summon_stack] = nil
            if not r[1] then
                error(r[2], 0)
            end
            return unpack(r, 2, r.n)
        end
        return original(component, ...)
    end
end

return M
