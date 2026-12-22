local Rules = require("randomforge/equipment/borrowed_time_rules")

local function direct_attacker(inst, attacker)
    return attacker ~= nil
        and attacker ~= inst
        and attacker:IsValid()
        and not attacker:HasTag("player")
        and (attacker.components.combat ~= nil or attacker:HasTag("projectile") or Rules.combat_effects[attacker.prefab])
        and not inst.components.combat:IsAlly(attacker)
end

local BorrowedTime = Class(function(self, inst)
    self.inst = inst
    self.cooldown_end = 0
    self.window_end = 0
    self.capacity = 0
    self.deferred = 0

    local combat = inst.components.combat
    local get_attacked = combat.GetAttacked_Internal
    combat.GetAttacked_Internal = function(component, attacker, ...)
        local previous = self.attacker
        self.attacker = direct_attacker(inst, attacker) and attacker or nil
        local ok, blocked = pcall(get_attacked, component, attacker, ...)
        self.attacker = previous
        if not ok then
            error(blocked, 0)
        end
        return blocked
    end

    local oldager = inst.components.oldager
    local on_take_damage = oldager.OnTakeDamage
    -- At this point native combat has already applied armor and damage defenses.
    oldager.OnTakeDamage = function(component, amount, overtime, cause, ignore_invincible, afflicter, ignore_absorb)
        if amount < 0 and afflicter ~= nil and not component._taking_time_damage then
            if self.attacker == afflicter then
                self.attacker = nil
                amount = self:Defer(amount)
            elseif
                overtime == false
                and Rules.direct_health_effects[afflicter.prefab]
                and direct_attacker(inst, afflicter)
                and not inst.components.health:IsInvincible()
                and not inst.is_teleporting
            then
                -- The beam's direct pulses enter health without calling Combat.
                amount = self:Defer(amount)
            end
        end
        return on_take_damage(component, amount, overtime, cause, ignore_invincible, afflicter, ignore_absorb)
    end

    inst:ListenForEvent("onwarpback", function(_, destination)
        if destination ~= nil and self.backstep == destination then
            self.backstep = nil
            self:ResolveWatch(false)
        end
    end)
    inst:ListenForEvent("death", function()
        self:EndWindow(false)
    end)
end)

local function remaining(deadline)
    return math.max(0, deadline - GetTime())
end

function BorrowedTime:EquippedQuality()
    if self.inst.age_state ~= "old" or self.inst.components.health:IsDead() then
        return nil
    end
    local weapon = self.inst.components.inventory:GetEquippedItem(EQUIPSLOTS.HANDS)
    if weapon == nil or weapon.prefab ~= Rules.prefab then
        return nil
    end
    local fueled = weapon.components.fueled
    local identity = weapon.components.rf_identity
    if
        fueled ~= nil
        and not fueled:IsEmpty()
        and identity ~= nil
        and identity:IsAssigned()
        and not identity:IsQuarantined()
    then
        return identity.record.quality
    end
end

function BorrowedTime:Publish()
    local classified = self.inst.player_classified
    if classified == nil or classified.rf_borrowed_window == nil then
        return
    end
    local ticks_left = math.ceil(remaining(self.window_end) / Rules.sync_interval)
    if classified.rf_borrowed_window:value() ~= ticks_left then
        classified.rf_borrowed_window:set(ticks_left)
        if self.inst == ThePlayer then
            self.inst:PushEvent("rf_borrowed_time_windowdirty")
        end
    end
end

function BorrowedTime:EndWindow(release)
    local deferred = self.deferred
    self.window_end, self.capacity, self.deferred, self.backstep = 0, 0, 0, nil
    if self.expiry ~= nil then
        self.expiry:Cancel()
        self.expiry = nil
    end
    if self.window_sync ~= nil then
        self.window_sync:Cancel()
        self.window_sync = nil
    end
    if release and deferred > 0 and not self.inst.components.health:IsDead() then
        self.inst.components.oldager:OnTakeDamage(-deferred / TUNING.OLDAGE_HEALTH_SCALE, false, "rf_borrowed_time")
    end
    self:Publish()
end

function BorrowedTime:ScheduleExpiry(duration)
    self.window_end = GetTime() + duration
    self.expiry = self.inst:DoTaskInTime(duration, function()
        self.expiry = nil
        self:EndWindow(true)
    end)
    self.window_sync = self.inst:DoPeriodicTask(Rules.sync_interval, function()
        self:Publish()
    end, 0)
end

function BorrowedTime:ExpireDue()
    if self.expiry ~= nil and remaining(self.window_end) == 0 then
        self:EndWindow(true)
    end
end

function BorrowedTime:Defer(amount)
    self:ExpireDue()
    local scale = TUNING.OLDAGE_HEALTH_SCALE
    local years = -amount * scale
    if self.expiry == nil then
        local quality = self:EquippedQuality()
        if quality == nil or remaining(self.cooldown_end) > 0 then
            return amount
        end
        local oldager = self.inst.components.oldager
        local health = self.inst.components.health
        local age = TUNING.WANDA_MAX_YEARS_OLD - health.currenthealth + oldager:GetCurrentYearPercent()
        if age + math.max(0, oldager.damage_remaining) + years < Rules.trigger_age then
            return amount
        end
        self.cooldown_end = GetTime() + Rules.cooldown
        self.capacity = Rules.capacity[quality]
        self:ScheduleExpiry(Rules.window[quality])
    end
    local deferred = math.min(self.capacity, years)
    self.capacity = self.capacity - deferred
    self.deferred = self.deferred + deferred
    self:Publish()
    return -(years - deferred) / scale
end

function BorrowedTime:ResolveWatch(heal)
    self:ExpireDue()
    if self.expiry ~= nil then
        if heal then
            self.cooldown_end = math.max(GetTime(), self.cooldown_end - Rules.heal_refund)
        end
        self:EndWindow(false)
    end
end

function BorrowedTime:OnSave()
    local cooldown = remaining(self.cooldown_end)
    if cooldown > 0 or self.deferred > 0 then
        return {
            cooldown = cooldown,
            window = remaining(self.window_end),
            capacity = self.capacity,
            deferred = self.deferred,
        }
    end
end

local function saved_amount(value, maximum)
    return type(value) == "number" and value == value and math.clamp(value, 0, maximum) or 0
end

function BorrowedTime:OnLoad(data)
    local maximum = Rules.capacity[#Rules.capacity]
    self.cooldown_end = GetTime() + saved_amount(data.cooldown, Rules.cooldown)
    self.deferred = saved_amount(data.deferred, maximum)
    self.capacity = saved_amount(data.capacity, maximum - self.deferred)
    if self.deferred > 0 then
        self:ScheduleExpiry(saved_amount(data.window, Rules.window[#Rules.window]))
    end
end

return BorrowedTime
