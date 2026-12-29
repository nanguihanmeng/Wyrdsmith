local BorrowedTime = require("randomforge/equipment/borrowed_time_rules")
local DamageQueue = require("randomforge/equipment/wanda_age_damage_queue")
local LunarHat = require("randomforge/equipment/lunarplant_hat_trait")
local M = {}

function M.Install(player, vitality, is_direct_hit, reduce_damage, on_health_loss)
    local health, oldager = player.components.health, player.components.oldager
    if
        oldager == nil
        or type(oldager.AddValidHealingCause) ~= "function"
        or type(oldager.OnTakeDamage) ~= "function"
        or type(oldager.OnUpdate) ~= "function"
        or type(oldager.StopDamageOverTime) ~= "function"
    then
        return false
    end

    local function notify(current_health, overtime)
        -- Let the native zero-delta update reach health without queuing age damage.
        local previous = oldager._taking_time_damage
        oldager._taking_time_damage = true
        local ok, err = pcall(current_health.ForceUpdateHUD, current_health, overtime)
        oldager._taking_time_damage = previous
        if not ok then
            error(err, 0)
        end
    end
    vitality:UseReserveAsRecoveryCap(notify)
    oldager:AddValidHealingCause(LunarHat.heal_cause)
    local function can_recover()
        -- Native healing replaces positive queued damage. Keep an early
        -- counter from consuming the pending loss or erasing unpaid damage.
        return oldager.damage_remaining <= 0
    end

    local queue = DamageQueue.New()
    local function clear()
        queue = DamageQueue.New()
    end
    local stop = oldager.StopDamageOverTime
    oldager.StopDamageOverTime = function(self, ...)
        clear()
        return stop(self, ...)
    end
    player:ListenForEvent("death", clear)
    player:ListenForEvent("ms_becameghost", clear)

    local take_damage, intake = oldager.OnTakeDamage
    oldager.OnTakeDamage = function(self, amount, overtime, cause, ignore_invincible, afflicter, ...)
        local takes_damage = amount < 0 and not self._taking_time_damage
        local direct = takes_damage and is_direct_hit(afflicter)
        -- Expired debt came from an enemy and has already passed the shield.
        local hostile = direct or (takes_damage and cause == BorrowedTime.debt_cause)
        local recovery_cap = health:GetMaxWithPenalty()
        local scale = TUNING.OLDAGE_HEALTH_SCALE
        if direct then
            amount = -reduce_damage(-amount * scale) / scale
        elseif amount > 0 and cause == LunarHat.heal_cause then
            if not can_recover() then
                return true
            end
            -- The hat computes recovery in actual life points. OldAger
            -- expects an unscaled healing input and applies its own scale.
            amount = amount / scale
        end
        local parent = intake
        local hit = { before = self.damage_remaining }
        intake = hit
        -- Borrowed Time has already installed its wrapper. Let it defer the
        -- remainder, then record only damage that native OldAger accepted.
        local ok, handled = pcall(take_damage, self, amount, overtime, cause, ignore_invincible, afflicter, ...)
        intake = parent
        if not ok then
            error(handled, 0)
        end
        local remaining = self.damage_remaining
        if parent ~= nil then
            -- Expiring Borrowed Time can add debt inside another intake.
            parent.before = remaining
        end
        if remaining < 0 then
            clear()
        elseif hostile and handled and remaining > math.max(0, hit.before) then
            DamageQueue.Record(queue, math.max(0, hit.before), remaining)
        end
        if direct and recovery_cap ~= health:GetMaxWithPenalty() then
            notify(health, true)
        end
        return handled
    end

    local update = oldager.OnUpdate
    oldager.OnUpdate = function(self, dt)
        if not DamageQueue.HasHits(queue) then
            return update(self, dt)
        end
        local active_queue = queue
        local before, remaining = health.currenthealth, self.damage_remaining
        local unqueued_age = self.year_timer + dt * (self.base_rate * self.rate)
        update(self, dt)
        if queue ~= active_queue then
            return
        end
        local consumed = math.max(0, remaining - math.max(0, self.damage_remaining))
        DamageQueue.Advance(queue, consumed, unqueued_age, math.max(0, before - health.currenthealth), on_health_loss)
        if not DamageQueue.HasHits(queue) then
            clear()
        end
    end
    return true, can_recover
end

return M
