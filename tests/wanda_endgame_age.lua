package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local WandaAge = require("randomforge/equipment/wanda_endgame_age")
local LunarHat = require("randomforge/equipment/lunarplant_hat_trait")
local BorrowedTime = require("randomforge/equipment/borrowed_time_rules")
TUNING = { OLDAGE_HEALTH_SCALE = 0.4 }

local function setup()
    local enemy, hat, events, hits = {}, {}, {}, {}
    local cap, shield, deferred, syncs = 60, 0, 0, 0
    local health = { currenthealth = 42 }
    local oldager = { damage_remaining = 0, year_timer = 0, base_rate = 1 / 40, rate = 0 }
    local player = { components = { health = health, oldager = oldager } }
    local healing = { pocketwatch_heal = true }
    function player:ListenForEvent(event, fn)
        events[event] = fn
    end
    function health:GetMaxWithPenalty()
        return cap
    end
    function health:ForceUpdateHUD()
        assert(oldager._taking_time_damage)
        syncs = syncs + 1
    end
    function health:DoDelta(amount, overtime, cause)
        oldager:OnTakeDamage(amount, overtime, cause)
    end
    function oldager:AddValidHealingCause(cause)
        healing[cause] = true
    end
    function oldager:StopDamageOverTime()
        self.damage_remaining = 0
    end
    function oldager:OnTakeDamage(amount, _, cause)
        if self._taking_time_damage then
            return false
        end
        local years = -amount * TUNING.OLDAGE_HEALTH_SCALE
        if years > 0 then
            local delayed = math.min(deferred, years)
            deferred = deferred - delayed
            self.damage_remaining = math.max(0, self.damage_remaining) + years - delayed
        elseif healing[cause] then
            self.damage_remaining = math.min(0, self.damage_remaining) + years
        end
        return true
    end
    function oldager:OnUpdate(dt)
        local remaining = self.damage_remaining
        local travel = math.min(math.abs(remaining), 4 * dt) * (remaining < 0 and -1 or 1)
        self.damage_remaining = remaining - travel
        local natural = remaining >= 0 and dt * self.base_rate * self.rate or 0
        local total = self.year_timer + natural + travel
        local years = math.floor(total)
        self.year_timer = total - years
        health.currenthealth = math.max(0, math.min(cap, health.currenthealth - years))
    end
    local vitality = {
        UseReserveAsRecoveryCap = function(_, notify)
            assert(type(notify) == "function")
        end,
    }
    local installed, can_recover = WandaAge.Install(player, vitality, function(source)
        return source == enemy
    end, function(years)
        local used = math.min(years, shield)
        shield, cap = shield - used, cap + used / 4
        return years - used
    end, function(loss, hit, continued)
        assert((hits[hit] ~= nil) == continued)
        hits[hit] = (hits[hit] or 0) + loss
        LunarHat.OnDamage(hat, loss, 1, hit, continued)
    end)
    assert(installed)
    hat.can_recover = can_recover
    return {
        age = oldager,
        health = health,
        hit = function(raw)
            oldager:OnTakeDamage(-raw, false, "spider", nil, enemy)
        end,
        step = function(frames)
            for _ = 1, frames do
                oldager:OnUpdate(1 / 30)
            end
        end,
        shield_and_clock = function()
            shield, deferred = 2, 1
        end,
        syncs = function()
            return syncs
        end,
        hat = hat,
        hits = hits,
        events = events,
    }
end

local wanda = setup()
wanda.hit(20.5)
wanda.step(30)
local first_loss, remaining = wanda.hat.loss, wanda.age.damage_remaining
assert(first_loss > 1 and first_loss < 8 and remaining > 0)
LunarHat.OnHit(wanda.hat, wanda.health, 8, 2)
assert(wanda.age.damage_remaining == remaining and wanda.hat.loss == first_loss and wanda.hat.ready == nil)
wanda.step(60)
assert(wanda.health.currenthealth == 34 and wanda.hat.loss == 8)
assert(wanda.hits[wanda.hat.hit] == 8)
LunarHat.OnHit(wanda.hat, wanda.health, 8, 2)
assert(math.abs(wanda.age.damage_remaining + 5.2) < 1e-7 and wanda.hat.loss == nil)
wanda.step(90)
assert(math.abs(wanda.health.currenthealth - wanda.age.year_timer - 39) < 1e-7)

wanda = setup()
wanda.hit(2)
wanda.step(30)
assert(wanda.age.damage_remaining == 0 and wanda.hat.loss == nil)
wanda.age.rate = 1
wanda.step(300)
assert(wanda.health.currenthealth == 41 and wanda.hat.loss == nil)

wanda = setup()
wanda.age:OnTakeDamage(-5, true, "fire")
wanda.hit(5)
wanda.hit(7.75)
wanda.age:OnTakeDamage(-5, true, "fire")
wanda.age:OnUpdate(3)
assert(wanda.health.currenthealth == 33 and wanda.hat.loss == 3)
local total, count = 0, 0
for _, loss in pairs(wanda.hits) do
    total, count = total + loss, count + 1
end
assert(total == 5 and count == 2)

wanda = setup()
wanda.shield_and_clock()
wanda.hit(10.5)
assert(math.abs(wanda.age.damage_remaining - 1.2) < 1e-7 and wanda.syncs() == 1)
wanda.step(30)
assert(wanda.hat.loss == 1)
wanda.age:OnTakeDamage(-5, false, BorrowedTime.debt_cause)
wanda.step(30)
assert(wanda.hat.loss == 2)

for _, cancel in ipairs({ "heal", "stop", "death", "ms_becameghost" }) do
    wanda = setup()
    wanda.hit(7.75)
    if cancel == "heal" then
        wanda.age:OnTakeDamage(8, false, "pocketwatch_heal")
    elseif cancel == "stop" then
        wanda.age:StopDamageOverTime()
    else
        wanda.events[cancel]()
    end
    wanda.step(90)
    assert(next(wanda.hits) == nil)
end

local hat, hit = {}, {}
LunarHat.OnDamage(hat, 1, 1, hit, false)
LunarHat.ClearPending(hat)
LunarHat.OnDamage(hat, 2, 1, hit, true)
assert(hat.loss == nil)

print("Wanda native age timing, per-hit loss, shield, deferred debt and hat recovery passed")
