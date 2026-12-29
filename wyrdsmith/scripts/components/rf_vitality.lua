local Rules = require("randomforge/equipment/quality_rules")
local VitalityRules = require("randomforge/equipment/vitality_rules")
local ArmorEffect = require("randomforge/equipment/armor_effect")

local Vitality = Class(function(self, inst)
    self.inst = inst
    self.enabled = true
    self.bound = {}
    self.fraction = 0
    local h = inst.components.health
    self.base = h.maxhealth
    self.queue = function()
        self:QueueRefresh()
    end
    for _, event in ipairs({ "equip", "unequip", "death", "ms_becameghost", "ms_respawnedfromghost" }) do
        inst:ListenForEvent(event, self.queue)
    end
    self.original_setmax = h.SetMaxHealth
    self.setmax_wrapper = function(health, amount, ...)
        if self.enabled then
            self.base = amount
            self.applied_max = nil
        end
        local result = self.original_setmax(health, amount, ...)
        if self.enabled then
            self:Refresh()
        end
        return result
    end
    h.SetMaxHealth = self.setmax_wrapper
    self.original_save = h.OnSave
    if type(h.OnSave) == "function" then
        self.save_wrapper = function(health, ...)
            local data, refs = self.original_save(health, ...)
            if
                self.enabled
                and data ~= nil
                and data.maxhealth ~= nil
                and (self.fraction > 0 or (self.life_reserve or 0) > 0)
            then
                local copy = {}
                for k, v in pairs(data) do
                    copy[k] = v
                end
                copy.maxhealth = self.base
                data = copy
            end
            return data, refs
        end
        h.OnSave = self.save_wrapper
    end
    self:QueueRefresh()
end)
function Vitality:QueueRefresh()
    if not self.enabled or self.task ~= nil then
        return
    end
    self.task = self.inst:DoTaskInTime(0, function()
        self.task = nil
        self:Refresh()
    end)
end
function Vitality:Unbind()
    for item in pairs(self.bound) do
        self.inst:RemoveEventCallback("randomforge_dirty", self.queue, item)
        self.inst:RemoveEventCallback("onremove", self.queue, item)
    end
    self.bound = {}
end
function Vitality:Calculate()
    self:Unbind()
    local h = self.inst.components.health
    if h.currenthealth <= 0 or self.inst:HasTag("playerghost") then
        return 0
    end
    local sum = 0
    local inv = self.inst.components.inventory
    for _, slot in ipairs({ EQUIPSLOTS.HEAD, EQUIPSLOTS.BODY, EQUIPSLOTS.HANDS }) do
        local item = inv and inv:GetEquippedItem(slot)
        if item ~= nil and item:IsValid() and (slot ~= EQUIPSLOTS.HANDS or Rules.Adapter(item.prefab) == "hybrid") then
            if not self.bound[item] then
                self.bound[item] = true
                self.inst:ListenForEvent("randomforge_dirty", self.queue, item)
                self.inst:ListenForEvent("onremove", self.queue, item)
            end
            local identity = item.components.rf_identity
            local record = identity and identity.record
            if not identity or identity:IsQuarantined() then
                record = nil
            end
            if record and record.versions.overflow_health == VitalityRules.version then
                local base = Rules.overflow_static and Rules.overflow_static[item.prefab]
                    or ArmorEffect.BaseAbsorption(identity)
                if type(base) == "number" and base >= 0 and base < 1 then
                    sum = sum + VitalityRules.Fraction(base, Rules.Multiplier(record.quality, record.strength))
                end
            end
        end
    end
    return math.min(VitalityRules.cap, sum)
end
function Vitality:Refresh(restore_current, in_health_delta)
    if not self.enabled or self.loading or not self.inst:IsValid() then
        return
    end
    local h = self.inst.components.health
    if self.applied_max == nil and restore_current == nil then
        -- First deferred refresh may follow vanilla OnLoad, which assigns
        -- maxhealth directly even when no RF component data was saved.
        self.base = h.maxhealth
    elseif self.applied_max ~= nil and h.maxhealth ~= self.applied_max then
        -- Direct external max-field changes are retained as a combined base;
        -- SetMaxHealth has an explicit wrapper and is the supported source API.
        local previous_reserve = self.reserve_notify == nil and (self.applied_reserve or 0) or 0
        self.base = (h.maxhealth + previous_reserve) / (1 + self.fraction)
    end
    local fraction = self:Calculate()
    local unreserved = math.min(65535, self.base * (1 + fraction))
    local penalty_scale = math.max(0.01, 1 - (h.penalty or 0))
    local reserve = math.min(unreserved * 0.75, (self.life_reserve or 0) / penalty_scale)
    local recovery_maximum = unreserved - reserve
    local maximum = self.reserve_notify ~= nil and unreserved or recovery_maximum
    local current = restore_current ~= nil and restore_current or h.currenthealth
    current = math.min(current, recovery_maximum * (1 - (h.penalty or 0)))
    local changed = h.maxhealth ~= maximum or h.currenthealth ~= current
    -- Native SetMaxHealth fills health. Do not call it for equipment bonuses.
    h.maxhealth = maximum
    h.currenthealth = current
    self.fraction = fraction
    self.applied_max = maximum
    self.applied_reserve = reserve
    self.unreserved = unreserved
    -- The enclosing native DoDelta already publishes max and current health.
    -- ForceUpdateHUD would dispatch a second DoDelta before the hit settles.
    if changed and not in_health_delta then
        local notify = self.reserve_notify or h.ForceUpdateHUD
        notify(h, true)
    end
end

function Vitality:UseReserveAsRecoveryCap(notify)
    local health = self.inst.components.health
    self.reserve_notify = notify
    self.original_getmax = health.GetMaxWithPenalty
    self.getmax_wrapper = function(h)
        local penalty_scale = 1 - (h.penalty or 0)
        return self.original_getmax(h) - (self.applied_reserve or 0) * penalty_scale
    end
    health.GetMaxWithPenalty = self.getmax_wrapper
end

function Vitality:GetUnreservedMax()
    local health = self.inst.components.health
    return (self.unreserved or health.maxhealth) * (1 - (health.penalty or 0))
end

function Vitality:SetLifeReserve(amount, restore_current, in_health_delta)
    self.life_reserve = amount
    -- Initialise the unreserved source before the first synchronous payment.
    if self.applied_max == nil and restore_current ~= nil then
        self.base = self.inst.components.health.maxhealth
    end
    self:Refresh(restore_current, in_health_delta)
end

function Vitality:OnSave()
    if self.fraction > 0 then
        return {
            schema = 1,
            base = self.base,
            current = self.inst.components.health.currenthealth,
            rule = VitalityRules.version,
        }
    end
end
function Vitality:OnLoad(data)
    if
        type(data) == "table"
        and data.schema == 1
        and data.rule == VitalityRules.version
        and type(data.base) == "number"
        and data.base > 0
        and data.base <= 65535
        and type(data.current) == "number"
        and data.current >= 0
        and data.current <= 65535
    then
        self.loading = true
        self.saved = data
        self.base = data.base
        self.applied_max = nil
    end
end
function Vitality:LoadPostPass()
    local saved = self.saved
    self.saved = nil
    self.loading = nil
    self:Refresh(saved and saved.current or nil)
end
function Vitality:OnRemoveFromEntity()
    self.enabled = false
    if self.task ~= nil then
        self.task:Cancel()
        self.task = nil
    end
    self:Unbind()
    for _, event in ipairs({ "equip", "unequip", "death", "ms_becameghost", "ms_respawnedfromghost" }) do
        self.inst:RemoveEventCallback(event, self.queue)
    end
    local h = self.inst.components.health
    if h.SetMaxHealth == self.setmax_wrapper then
        h.SetMaxHealth = self.original_setmax
    end
    if h.OnSave == self.save_wrapper then
        h.OnSave = self.original_save
    end
    if self.getmax_wrapper ~= nil and h.GetMaxWithPenalty == self.getmax_wrapper then
        h.GetMaxWithPenalty = self.original_getmax
    end
    if self.inst:IsValid() then
        h.maxhealth = self.base
        h.currenthealth = math.min(h.currenthealth, self.base * (1 - (h.penalty or 0)))
        local notify = self.reserve_notify or h.ForceUpdateHUD
        notify(h, true)
    end
end
return Vitality
