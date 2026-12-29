local BorrowedTime = require("randomforge/equipment/borrowed_time_rules")
local M = {}

function M.Install(player, vitality, is_direct_hit, reduce_damage, on_health_loss)
    local health, oldager = player.components.health, player.components.oldager
    if
        oldager == nil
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

    local queued_hits, processed_age, hit_reached = {}, 0, false
    local function clear()
        queued_hits, processed_age, hit_reached = {}, 0, false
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
        if direct then
            local scale = TUNING.OLDAGE_HEALTH_SCALE
            amount = -reduce_damage(-amount * scale) / scale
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
            queued_hits[#queued_hits + 1] = processed_age + math.max(0, hit.before)
        end
        if direct and recovery_cap ~= health:GetMaxWithPenalty() then
            notify(health, true)
        end
        return handled
    end

    local update = oldager.OnUpdate
    oldager.OnUpdate = function(self, dt)
        local before, remaining = health.currenthealth, self.damage_remaining
        update(self, dt)
        -- OldAger drains a shared pool; a hit begins when aging reaches its
        -- position in that pool. Keep fractional progress until life drops.
        if #queued_hits > 0 and remaining > 0 then
            processed_age = processed_age + math.max(0, remaining - math.max(0, self.damage_remaining))
            while queued_hits[1] ~= nil and queued_hits[1] + 1e-7 < processed_age do
                table.remove(queued_hits, 1)
                hit_reached = true
            end
            if #queued_hits == 0 then
                processed_age = 0
            end
        end
        if hit_reached and health.currenthealth < before then
            hit_reached = false
            on_health_loss(before - health.currenthealth)
        end
    end
    return true
end

return M
