-- The two equipment traits attach only to validated records carrying the exclusive rule marker.
-- Native hat cooldown and parry callbacks remain the entry points.
-- Blocked events may omit the weapon. Cleanup preserves wrappers installed by other mods.
local TraitRules = require("randomforge/equipment/trait_rules")
local Rules = require("randomforge/equipment/quality_rules")

local unpack_ = table.unpack or unpack

local function pack(...)
    return { n = select("#", ...), ... }
end

local Traits = {}
Traits.version = TraitRules.version

local PREFAB_HAT = "ruinshat"
local PREFAB_SHIELD = "wathgrithr_shield"

local function IsFinitePositive(x)
    return type(x) == "number" and x == x and x > 0 and x < math.huge
end

local function EquippedInHands(owner, inst)
    return owner ~= nil
        and owner.components ~= nil
        and owner.components.inventory ~= nil
        and owner.components.inventory:GetEquippedItem(EQUIPSLOTS.HANDS) == inst
end

local function EquippedOnHead(owner, inst)
    return owner ~= nil
        and owner.components ~= nil
        and owner.components.inventory ~= nil
        and owner.components.inventory:GetEquippedItem(EQUIPSLOTS.HEAD) == inst
end

-- Present, non-limbo entity. Death is allowed: a killing blow is still our hit.
local function StillPresent(target)
    return target ~= nil
        and target.IsValid ~= nil
        and target:IsValid()
        and target.IsInLimbo ~= nil
        and not target:IsInLimbo()
end

-- Enemy predicate used when *capturing* a native event: alive at capture time.
local function IsEnemyForCapture(owner, target, incoming)
    if owner == nil or target == nil or target == owner then
        return false
    end
    if target.IsValid == nil or not target:IsValid() then
        return false
    end
    if target.IsInLimbo == nil or target:IsInLimbo() then
        return false
    end
    local c = target.components
    if c == nil or c.combat == nil then
        return false
    end
    if c.health ~= nil and c.health.IsDead ~= nil and c.health:IsDead() then
        return false
    end
    local oc = owner.components ~= nil and owner.components.combat or nil
    if oc ~= nil then
        if type(oc.IsAlly) == "function" and oc:IsAlly(target) then
            return false
        end
        -- A shield can absorb an enemy that the wearer cannot currently hit
        -- back (e.g. elevated/ranged source or a panicking wearer). Outgoing
        -- secondary selection still uses native targetability.
        if not incoming and type(oc.CanTarget) == "function" and not oc:CanTarget(target) then
            return false
        end
    end
    if incoming and owner.isplayer and target.isplayer and (TheNet == nil or not TheNet:GetPVPEnabled()) then
        return false
    end
    return true
end

-- ===========================================================================
-- ruinshat: 晶辉回响 (crystal echo)
-- ===========================================================================

local function ClearHatTransient(state)
    state.earned = 0
    state.pending = nil
    state.last_hit_time = nil
end

local function HatPrereqsOK(inst)
    local armor = inst ~= nil and inst.components ~= nil and inst.components.armor or nil
    return type(inst.procfn) == "function"
        and type(inst.onattach) == "function"
        and type(inst.ondetach) == "function"
        and armor ~= nil
        and type(armor.GetAbsorption) == "function"
end

-- Correlate one blocked/attacked owner event with the ordinary-absorption fact
-- recorded by the wrapped armor.GetAbsorption: same tick, same native shield
-- cycle, same attacker (and same weapon when the event supplies one).
local function CorrelateHat(state, inst, owner, data)
    if not state.active or data == nil or owner == nil then
        return
    end
    local od = data.original_damage
    if not IsFinitePositive(od) then
        return
    end -- planar / environmental / NaN / inf
    if data.redirected then
        return
    end -- parry redirect, not our shield
    if not IsEnemyForCapture(owner, data.attacker, true) then
        return
    end -- self / ally / invalid
    if not inst:HasTag("forcefield") then
        return
    end -- not currently shield-blocking
    local pending = state.pending
    if pending == nil then
        return
    end
    if pending.tick ~= GetTick() then
        state.pending = nil
        return
    end
    if pending.cycle ~= state.cycle then
        state.pending = nil
        return
    end
    if pending.attacker ~= data.attacker then
        return
    end
    if not pending.wear then
        return
    end -- armor took no positive ordinary wear
    if data.weapon ~= nil and pending.weapon ~= data.weapon then
        return
    end
    if not EquippedOnHead(owner, inst) then
        return
    end
    local now = GetTime()
    if state.last_hit_time ~= nil and now - state.last_hit_time < TraitRules.glow_interval then
        state.pending = nil
        return
    end
    local perhit, cap = TraitRules.Glow(state.q)
    state.pending = nil
    if perhit <= 0 then
        return
    end
    local earned = state.earned + perhit
    if earned > cap then
        earned = cap
    end
    state.earned = earned
    state.last_hit_time = now
end

-- Natural-duration credit: banked glow trims the *new* native cooldown. The
-- delay is floored at (native cooldown - approved cap) so the shield can never
-- be re-armed faster than the table allows.
local function ApplyCooldownCredit(state, inst, owner, cycle)
    if not state.active or state.duration_cycle ~= cycle then
        return
    end
    local credit = state.earned
    state.earned = 0
    state.pending = nil
    if credit <= 0 or credit ~= credit or credit >= math.huge then
        return
    end
    if inst:HasTag("forcefield") then
        return
    end -- a new cycle already started
    if owner == nil or not owner:IsValid() or not EquippedOnHead(owner, inst) then
        return
    end
    local newtask = inst._task
    if newtask == nil or newtask == state.duration_task then
        return
    end
    local fn = newtask.fn
    if type(fn) ~= "function" then
        return
    end
    local period = type(newtask.period) == "number" and newtask.period or nil
    if period == nil and TUNING ~= nil and type(TUNING.ARMOR_RUINSHAT_COOLDOWN) == "number" then
        period = TUNING.ARMOR_RUINSHAT_COOLDOWN
    end
    if period == nil then
        return
    end
    local remaining = type(newtask.NextTime) == "function" and newtask:NextTime() or nil
    if remaining == nil then
        remaining = GetTime() + period
    end
    local _, cap = TraitRules.Glow(state.q)
    local floor = period - cap
    if floor < 0 then
        floor = 0
    end
    local delay = remaining - GetTime() - credit
    if delay < floor then
        delay = floor
    end
    if delay < 0 then
        delay = 0
    end
    -- Cancel only the exact native cooldown task and reschedule its own fn.
    newtask:Cancel()
    inst._task = inst:DoTaskInTime(delay, fn)
end

-- The exact native duration task captured on a fresh false->forcefield
-- transition. Eligibility is decided BEFORE the native callback (still the
-- current active native duration task on this cycle) and credit is only applied
-- after the native callback created the native cooldown.
local function HatDurationWrapper(state, inst, task, cycle, native_fn, ...)
    local args = pack(...)
    local eligible = state.active
        and state.duration_task == task
        and state.duration_cycle == cycle
        and inst._task == task
        and inst:HasTag("forcefield")
        and state.duration_owner ~= nil
        and state.duration_owner:IsValid()
        and EquippedOnHead(state.duration_owner, inst)
    local r = pack(native_fn(unpack_(args, 1, args.n)))
    if eligible then
        ApplyCooldownCredit(state, inst, state.duration_owner, cycle)
    end
    return unpack_(r, 1, r.n)
end

local function NewHatState(inst)
    local state = {
        active = true,
        inst = inst,
        armor = inst.components.armor,
        earned = 0,
        pending = nil,
        last_hit_time = nil,
        cycle = 0,
        duration_task = nil,
        duration_cycle = 0,
        duration_owner = nil,
        owner = nil,
        q = nil,
        forward_procfn = nil,
        forward_onattach = nil,
        forward_ondetach = nil,
        forward_getabsorption = nil,
    }

    -- Full return list and nil holes preserved for every native call.
    state.absorb_wrapper = function(component, ...)
        local args = pack(...)
        local r = pack(state.forward_getabsorption(component, unpack_(args, 1, args.n)))
        if state.active and r[1] == 1 and inst:HasTag("forcefield") then
            state.pending = {
                tick = GetTick(),
                cycle = state.cycle,
                attacker = args[1],
                weapon = args[2],
                wear = false,
            }
        end
        return unpack_(r, 1, r.n)
    end

    state.wear_wrapper = function(item, amount)
        if
            state.active
            and state.pending ~= nil
            and IsFinitePositive(amount)
            and state.pending.tick == GetTick()
            and state.pending.cycle == state.cycle
        then
            state.pending.wear = true
        end
    end

    state.blocked_wrapper = function(owner, data)
        CorrelateHat(state, inst, owner, data) -- native pushes "blocked" when the shield blocks all
    end

    state.proc_wrapper = function(...)
        local args = pack(...)
        local before = inst:HasTag("forcefield")
        local r = pack(state.forward_procfn(unpack_(args, 1, args.n))) -- original exactly once
        if state.active then
            local after = inst:HasTag("forcefield")
            if after and not before then
                -- Fresh native shield cycle: capture and wrap its duration task.
                state.cycle = state.cycle + 1
                ClearHatTransient(state)
                local task = inst._task
                state.duration_task = task
                state.duration_cycle = state.cycle
                state.duration_owner = (args.n >= 1 and args[1]) or state.owner
                if task ~= nil and type(task.fn) == "function" then
                    local native_fn = task.fn
                    local cycle = state.cycle
                    task.fn = function(...)
                        return HatDurationWrapper(state, inst, task, cycle, native_fn, ...)
                    end
                end
            end
            CorrelateHat(state, inst, args[1], args[2]) -- "attacked" leak path (e.g. planar leak)
        end
        return unpack_(r, 1, r.n)
    end

    state.attach_wrapper = function(...)
        local args = pack(...)
        local r = pack(state.forward_onattach(unpack_(args, 1, args.n)))
        if state.active then
            state.owner = inst._owner
            if state.owner ~= nil then
                inst:RemoveEventCallback("blocked", state.blocked_wrapper, state.owner)
                inst:ListenForEvent("blocked", state.blocked_wrapper, state.owner)
            end
        end
        return unpack_(r, 1, r.n)
    end

    state.detach_wrapper = function(...)
        local args = pack(...)
        local r = pack(state.forward_ondetach(unpack_(args, 1, args.n)))
        if state.active then
            if state.owner ~= nil then
                inst:RemoveEventCallback("blocked", state.blocked_wrapper, state.owner)
                state.owner = nil
            end
            state.duration_task = nil
            state.duration_owner = nil
            ClearHatTransient(state)
        end
        return unpack_(r, 1, r.n)
    end

    return state
end

-- Adopt the current slots as our "forward" targets, install our wrappers only
-- where we still own the slot (never clobber a foreign outer wrapper), and fix
-- owner subscriptions for the load path (already equipped before we wrapped).
local function HatInstall(state, inst)
    -- Capture this installation's live chain. Identity.RemoveEffect can replace
    -- ArmorEffect's getter during same-entity loads; caching a first-ever getter
    -- on the entity would silently bypass later installations.
    state.forward_procfn = inst.procfn
    state.forward_onattach = inst.onattach
    state.forward_ondetach = inst.ondetach
    state.forward_getabsorption = inst.components.armor.GetAbsorption
    inst.procfn = state.proc_wrapper
    inst.onattach = state.attach_wrapper
    inst.ondetach = state.detach_wrapper
    inst.components.armor.GetAbsorption = state.absorb_wrapper
    inst:ListenForEvent("armordamaged", state.wear_wrapper)
    state.remove_fn = function()
        local id = inst.components and inst.components.rf_identity
        if state.active and id and id._exclusive_hat == state then
            Traits.Remove(id)
        end
    end
    inst:ListenForEvent("onremove", state.remove_fn)
    local owner = inst._owner
    if owner ~= nil then
        inst:RemoveEventCallback("attacked", state.forward_procfn, owner)
        inst:RemoveEventCallback("onremove", state.forward_ondetach, owner)
        inst:ListenForEvent("attacked", state.proc_wrapper, owner)
        inst:ListenForEvent("onremove", state.detach_wrapper, owner)
        inst:ListenForEvent("blocked", state.blocked_wrapper, owner)
        state.owner = owner
    end
    return true
end

local function ApplyHat(identity, inst, q)
    if not HatPrereqsOK(inst) then
        return false
    end
    local state = identity._exclusive_hat
    if state == nil or state.active == false or state.inst ~= inst then
        state = NewHatState(inst)
        identity._exclusive_hat = state
        HatInstall(state, inst)
    end
    if state.q ~= q or state.s ~= identity.record.strength then
        state.q = q
        state.s = identity.record.strength
        ClearHatTransient(state)
    end
    return true
end

local function RemoveHat(identity, inst, state)
    if not state.active then
        return
    end
    state.active = false
    inst:RemoveEventCallback("armordamaged", state.wear_wrapper)
    inst:RemoveEventCallback("onremove", state.remove_fn)
    local owner = state.owner or inst._owner
    if owner ~= nil then
        inst:RemoveEventCallback("blocked", state.blocked_wrapper, owner)
        inst:RemoveEventCallback("attacked", state.proc_wrapper, owner)
        inst:RemoveEventCallback("onremove", state.detach_wrapper, owner)
    end
    if state.armor.GetAbsorption == state.absorb_wrapper then
        state.armor.GetAbsorption = state.forward_getabsorption
    end
    if inst.procfn == state.proc_wrapper then
        inst.procfn = state.forward_procfn
    end
    if inst.onattach == state.attach_wrapper then
        inst.onattach = state.forward_onattach
    end
    if inst.ondetach == state.detach_wrapper then
        inst.ondetach = state.forward_ondetach
    end
    -- Rebind the actual effective native chain. Foreign outer callbacks remain
    -- in place; their retained adapter closures have already become inert.
    if owner ~= nil and owner:IsValid() and inst:IsValid() then
        inst:ListenForEvent("attacked", inst.procfn, owner)
        inst:ListenForEvent("onremove", inst.ondetach, owner)
    end
    state.owner = nil
    state.duration_task = nil
    state.duration_owner = nil
    state.duration_cycle = 0
    ClearHatTransient(state)
end

-- ===========================================================================
-- wathgrithr_shield: 破阵回震 (shockwave)
-- ===========================================================================

local function ClearEcho(state)
    state.pending = nil
    state.attempt = nil
    if state.timer ~= nil then
        state.timer:Cancel()
        state.timer = nil
    end
end

local function CurrentShieldOwner(inst)
    local ii = inst.components ~= nil and inst.components.inventoryitem or nil
    local eq = inst.components ~= nil and inst.components.equippable or nil
    local owner = ii ~= nil and ii.owner or nil
    if owner ~= nil and owner:IsValid() and (eq == nil or eq:IsEquipped()) then
        return owner
    end
end

local function SyncShieldOwner(state, inst)
    local owner = CurrentShieldOwner(inst)
    if state.owner == owner then
        return
    end
    ClearEcho(state)
    if state.owner ~= nil then
        inst:RemoveEventCallback("onhitother", state.hit_wrapper, state.owner)
        inst:RemoveEventCallback("onattackother", state.attempt_wrapper, state.owner)
        inst:RemoveEventCallback("onmissother", state.miss_wrapper, state.owner)
        inst:RemoveEventCallback("armorbroke", state.broke_wrapper, state.owner)
        inst:RemoveEventCallback("onremove", state.owner_remove_fn, state.owner)
    end
    state.owner = owner
    if owner ~= nil then
        inst:ListenForEvent("onhitother", state.hit_wrapper, owner)
        inst:ListenForEvent("onattackother", state.attempt_wrapper, owner)
        inst:ListenForEvent("onmissother", state.miss_wrapper, owner)
        inst:ListenForEvent("armorbroke", state.broke_wrapper, owner)
        inst:ListenForEvent("onremove", state.owner_remove_fn, owner)
    end
end

-- onparryfn runs only on a native successful parry (TryParry gate). Its damage
-- argument is the ordinary Combat redirect input, never a sum of channels.
local function SeedEcho(state, inst, owner, attacker, damage)
    if not IsFinitePositive(damage) then
        return
    end
    if owner == nil or not owner:IsValid() then
        return
    end
    if not EquippedInHands(owner, inst) then
        return
    end
    if not IsEnemyForCapture(owner, attacker, true) then
        return
    end
    local ratio, cap = TraitRules.Echo(state.q)
    if ratio <= 0 or cap <= 0 then
        return
    end
    local amount = damage * ratio
    if amount > cap then
        amount = cap
    end
    state.pending = amount -- refresh, never stack
    state.attempt = nil
    if state.timer ~= nil then
        state.timer:Cancel()
    end
    state.timer = inst:DoTaskInTime(TraitRules.echo_seconds, function()
        state.timer = nil
        state.pending = nil
        state.attempt = nil
    end)
end

local function EchoBurst(state, inst, owner, main, amount)
    if not IsFinitePositive(amount) then
        return
    end
    local mx, my, mz = main.Transform:GetWorldPosition()
    local ents = TheSim:FindEntities(mx, my, mz, TraitRules.echo_radius, { "_combat" }, { "FX", "INLIMBO", "DECOR" })
    local cands = {}
    for i = 1, #ents do
        local ent = ents[i]
        if ent ~= main and ent ~= owner and IsEnemyForCapture(owner, ent) then
            local ex, _, ez = ent.Transform:GetWorldPosition()
            local dx, dz = ex - mx, ez - mz
            cands[#cands + 1] = { ent = ent, dsq = dx * dx + dz * dz }
        end
    end
    table.sort(cands, function(a, b)
        if a.dsq ~= b.dsq then
            return a.dsq < b.dsq
        end
        return a.ent.GUID < b.ent.GUID
    end)
    local n = #cands
    if n > TraitRules.echo_targets then
        n = TraitRules.echo_targets
    end
    state.echoing = true
    local ok, err = pcall(function()
        for i = 1, n do
            local victim = cands[i].ent
            if
                victim:IsValid()
                and not victim:IsInLimbo()
                and victim.components ~= nil
                and victim.components.combat ~= nil
                and not (victim.components.health ~= nil and victim.components.health:IsDead())
            then
                -- Ordinary damage only: no weapon (no Q/S/character re-multiply),
                -- no planar channel. Victim defenses still run in its GetAttacked.
                require("randomforge/history/boss_history").WithSource(
                    inst,
                    victim.components.combat.GetAttacked,
                    victim.components.combat,
                    owner,
                    amount,
                    nil,
                    nil,
                    nil
                )
            end
        end
    end)
    state.echoing = false
    if not ok then
        error(err, 0)
    end -- preserve the original error, flag reset
end

local function ConsumeEcho(state, inst, owner, data)
    if not state.active or state.echoing then
        return
    end -- reentrancy guard
    local amount = state.pending
    if amount == nil then
        return
    end
    if data == nil or data.weapon ~= inst then
        return
    end -- only this shield's real landed hit
    local attempt = state.attempt
    if attempt == nil then
        return
    end -- no native onattackother attempt
    if attempt.tick ~= GetTick() or attempt.target ~= data.target then
        state.attempt = nil
        return
    end
    state.attempt = nil
    local main = data.target
    if not StillPresent(main) then
        return
    end -- removed / limbo target rejected
    if not EquippedInHands(owner, inst) then
        return
    end -- same owner still holding it
    -- Consume before the burst, even with no secondary targets.
    state.pending = nil
    if state.timer ~= nil then
        state.timer:Cancel()
        state.timer = nil
    end
    EchoBurst(state, inst, owner, main, amount)
end

local function NewShieldState(inst, parry)
    local state = {
        active = true,
        inst = inst,
        parry = parry,
        q = nil,
        pending = nil,
        timer = nil,
        owner = nil,
        attempt = nil,
        echoing = false,
        forward_onparryfn = nil,
    }

    state.onparry_wrapper = function(component, doer, attacker, damage)
        local r = pack(state.forward_onparryfn(component, doer, attacker, damage)) -- original exactly once
        if state.active then
            SeedEcho(state, inst, doer, attacker, damage)
        end
        return unpack_(r, 1, r.n)
    end
    state.attempt_wrapper = function(owner, data)
        if state.active and data ~= nil and data.weapon == inst and IsEnemyForCapture(owner, data.target) then
            state.attempt = { target = data.target, tick = GetTick() }
        end
    end
    state.miss_wrapper = function(owner, data)
        if state.active and data ~= nil and data.weapon == inst then
            state.attempt = nil
        end
    end
    state.hit_wrapper = function(owner, data)
        ConsumeEcho(state, inst, owner, data)
    end
    state.broke_wrapper = function(owner, data)
        if data ~= nil and data.armor == inst then
            ClearEcho(state)
        end
    end
    state.owner_remove_fn = function()
        ClearEcho(state)
    end
    state.equip_fn = function()
        SyncShieldOwner(state, inst)
    end
    state.unequip_fn = function()
        ClearEcho(state)
        SyncShieldOwner(state, inst)
    end
    state.remove_fn = function()
        local id = inst.components and inst.components.rf_identity
        if state.active and id and id._exclusive_shield == state then
            Traits.Remove(id)
        end
    end

    return state
end

local function ApplyShield(identity, inst, q)
    local parry = inst.components ~= nil and inst.components.parryweapon or nil
    if parry == nil or type(parry.onparryfn) ~= "function" then
        return false
    end
    if inst._rf_shield_installed == nil then
        inst._rf_shield_native_onparryfn = parry.onparryfn
        inst._rf_shield_installed = true
    end
    local state = identity._exclusive_shield
    if state == nil or state.active == false or state.parry ~= parry then
        state = NewShieldState(inst, parry)
        identity._exclusive_shield = state
        inst:ListenForEvent("equipped", state.equip_fn)
        inst:ListenForEvent("unequipped", state.unequip_fn)
        inst:ListenForEvent("onremove", state.remove_fn)
    end
    state.forward_onparryfn = inst._rf_shield_native_onparryfn
    if state.q ~= q or state.s ~= identity.record.strength then
        state.q = q
        state.s = identity.record.strength
        ClearEcho(state)
    end
    local cur = parry.onparryfn
    if cur == inst._rf_shield_native_onparryfn or cur == inst._rf_shield_tail_onparryfn then
        parry.onparryfn = state.onparry_wrapper
        inst._rf_shield_tail_onparryfn = state.onparry_wrapper
    end
    SyncShieldOwner(state, inst)
    return true
end

local function RemoveShield(identity, inst, state)
    if state.active == false then
        return
    end
    state.active = false
    ClearEcho(state)
    if state.owner ~= nil then
        local owner = state.owner
        if owner:IsValid() then
            inst:RemoveEventCallback("onhitother", state.hit_wrapper, owner)
            inst:RemoveEventCallback("onattackother", state.attempt_wrapper, owner)
            inst:RemoveEventCallback("onmissother", state.miss_wrapper, owner)
            inst:RemoveEventCallback("armorbroke", state.broke_wrapper, owner)
            inst:RemoveEventCallback("onremove", state.owner_remove_fn, owner)
        end
        state.owner = nil
    end
    if inst ~= nil and inst:IsValid() then
        inst:RemoveEventCallback("equipped", state.equip_fn)
        inst:RemoveEventCallback("unequipped", state.unequip_fn)
        inst:RemoveEventCallback("onremove", state.remove_fn)
    end
    if state.parry ~= nil and state.parry.onparryfn == state.onparry_wrapper then
        state.parry.onparryfn = state.forward_onparryfn
    end
end

-- ===========================================================================
-- public API
-- ===========================================================================

local function ShieldPrereqsOK(inst)
    local parry = inst ~= nil and inst.components ~= nil and inst.components.parryweapon or nil
    return parry ~= nil and type(parry.onparryfn) == "function"
end

--- True when this adapter should act. Unmarked (old / P1-P6) records are a
--- legitimate no-op: return true so Identity:Apply() is not blocked, but the
--- marker never enables any trait. Marked records must be fully legal per the
--- production Rules and have their native prerequisites present.
function Traits.CanApply(identity)
    if identity == nil then
        return false
    end
    local inst = identity.inst
    if inst == nil or inst:IsValid() == false then
        return false
    end
    if identity.quarantine ~= nil then
        return false
    end
    local record = identity.record
    if type(record) ~= "table" then
        return false
    end
    if type(record.versions) ~= "table" or record.versions.exclusive_traits == nil then
        return true -- unmarked / legacy: nothing to do, safe no-op
    end
    -- Marked: real production legality, not a local guess.
    if record.versions.exclusive_traits ~= TraitRules.version then
        return false
    end
    if not Rules.ValidateRecord(record, inst.prefab) then
        return false
    end
    if inst.prefab == PREFAB_HAT then
        return HatPrereqsOK(inst)
    end
    if inst.prefab == PREFAB_SHIELD then
        return ShieldPrereqsOK(inst)
    end
    return false
end

function Traits.Apply(identity)
    if identity == nil or identity.inst == nil then
        return false
    end
    local inst = identity.inst
    local record = identity.record
    if not Traits.CanApply(identity) then
        Traits.Remove(identity)
        return false
    end
    if type(record) ~= "table" or type(record.versions) ~= "table" or record.versions.exclusive_traits == nil then
        -- Unmarked legacy record: ensure no stale adapter layer remains.
        Traits.Remove(identity)
        return true
    end
    local q = record.quality
    if inst.prefab == PREFAB_HAT then
        return ApplyHat(identity, inst, q)
    end
    if inst.prefab == PREFAB_SHIELD then
        return ApplyShield(identity, inst, q)
    end
    return false
end

function Traits.Remove(identity)
    if identity == nil then
        return
    end
    local inst = identity.inst
    local hat = identity._exclusive_hat
    if hat ~= nil then
        RemoveHat(identity, inst, hat)
        identity._exclusive_hat = nil
    end
    local shield = identity._exclusive_shield
    if shield ~= nil then
        RemoveShield(identity, inst, shield)
        identity._exclusive_shield = nil
    end
end

return Traits
