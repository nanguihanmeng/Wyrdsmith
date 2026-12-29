package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local WandaAge = require("randomforge/equipment/wanda_endgame_age")
TUNING = { OLDAGE_HEALTH_SCALE = 0.4 }

local enemy = {}
local cap, shield, deferred, age_fraction, sync_count, losses = 60, 4, 0, 0, 0, {}
local health, oldager = { currenthealth = 30 }, { damage_remaining = 0 }
local events = {}
local player = { components = { health = health, oldager = oldager } }

function player:ListenForEvent(name, fn)
    events[name] = fn
end

function health:GetMaxWithPenalty()
    return cap
end

function health:ForceUpdateHUD()
    assert(oldager._taking_time_damage and oldager.damage_remaining >= 0)
    sync_count = sync_count + 1
end

function oldager:StopDamageOverTime()
    self.damage_remaining = 0
end

function oldager:OnTakeDamage(amount, _, cause)
    if self._taking_time_damage then
        return false
    end
    if cause == "pocketwatch_heal" then
        self.damage_remaining = -amount * TUNING.OLDAGE_HEALTH_SCALE
    elseif amount < 0 then
        local years = -amount * TUNING.OLDAGE_HEALTH_SCALE
        local delayed = math.min(deferred, years)
        deferred = deferred - delayed
        self.damage_remaining = math.max(0, self.damage_remaining) + years - delayed
    end
    return true
end

function oldager:OnUpdate(years)
    local consumed = math.min(years, math.max(0, self.damage_remaining))
    self.damage_remaining = self.damage_remaining - consumed
    local total = age_fraction + consumed
    health.currenthealth = health.currenthealth - math.floor(total)
    age_fraction = total % 1
end

local vitality = {}
function vitality:UseReserveAsRecoveryCap(notify)
    assert(type(notify) == "function")
end

local function reduce_damage(years)
    local used = math.min(years, shield)
    shield, cap = shield - used, cap + used / 4
    return years - used
end

assert(WandaAge.Install(
    player,
    vitality,
    function(source)
        return source == enemy
    end,
    reduce_damage,
    function(amount)
        losses[#losses + 1] = amount
    end
))

-- The native queue can hold environmental damage before a tracked hit.
oldager:OnTakeDamage(-5, true, "fire")
oldager:OnTakeDamage(-10, nil, "spider", nil, enemy)
assert(shield == 0 and oldager.damage_remaining == 2 and sync_count == 1)
oldager:OnUpdate(2)
assert(health.currenthealth == 28 and #losses == 0)

-- Only the remaining damage enters the queue after the shield and clock.
shield, deferred = 2, 1
oldager:OnTakeDamage(-10, nil, "spider", nil, enemy)
assert(shield == 0 and deferred == 0 and oldager.damage_remaining == 1 and sync_count == 2)
oldager:OnUpdate(0.5)
assert(#losses == 0)
oldager:OnUpdate(0.5)
assert(#losses == 1 and losses[1] == 1)
oldager:OnUpdate(1)
assert(#losses == 1)

-- A new heal cancels the age debt before the pending damage reaches health.
oldager:OnTakeDamage(-5, nil, "spider", nil, enemy)
oldager:OnTakeDamage(8, true, "pocketwatch_heal")
oldager:OnUpdate(4)
assert(#losses == 1)
oldager:StopDamageOverTime()
oldager:OnTakeDamage(-5, true, "fire")
oldager:OnUpdate(2)
assert(#losses == 1)

-- Released clock debt should be attributed once without spending a new shield.
shield = 4
oldager:OnTakeDamage(-5, false, "rf_borrowed_time")
assert(shield == 4 and oldager.damage_remaining == 2)
oldager:OnUpdate(2)
assert(#losses == 2)

assert(events.death and events.ms_becameghost)
print("Wanda age conversion, shield and clock order, and delayed hit attribution passed")
