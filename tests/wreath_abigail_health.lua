package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local Wreath = require("randomforge/equipment/wraith_wreath")

EQUIPSLOTS = { HEAD = "head" }

local function entity()
    local inst = { components = {}, listeners = {}, tags = {}, valid = true }
    function inst:IsValid()
        return self.valid
    end
    function inst:HasTag(tag)
        return self.tags[tag] == true
    end
    function inst:ListenForEvent(event, callback, source)
        source = source or self
        source.listeners[event] = source.listeners[event] or {}
        source.listeners[event][callback] = true
    end
    function inst:RemoveEventCallback(event, callback, source)
        source = source or self
        if source.listeners[event] ~= nil then
            source.listeners[event][callback] = nil
        end
    end
    function inst:PushEvent(event, data)
        for callback in pairs(self.listeners[event] or {}) do
            callback(self, data)
        end
    end
    function inst:DoTaskInTime(_, callback)
        callback()
    end
    return inst
end

local function modifier()
    return {
        AddBonus = function() end,
        RemoveBonus = function() end,
        SetModifier = function() end,
        RemoveModifier = function() end,
    }
end

local player = entity()
player.prefab = "wendy"
local wreath = {
    _rf_wreath_bonuses = { health = 0.20 },
    IsValid = function()
        return true
    end,
}
local equipped = wreath
local inventory = {
    GetEquippedItem = function()
        return equipped
    end,
    ApplyDamage = function()
        return 0
    end,
}
player.components.inventory = inventory
player.components.ghostlybond = { summoned = true }
player.components.pethealthbar = {
    max = 0,
    SetMaxHealth = function(self, maximum)
        self.max = maximum
    end,
}

local ghost = entity()
ghost.base_max_health = 150
ghost.bonus_max_health = 30
ghost.components.planardamage = modifier()
ghost.components.planardefense = modifier()
ghost.components.combat = {
    CalcDamage = function(_, damage)
        return damage
    end,
}
ghost.LinkToPlayer = function(self, owner)
    self._playerlink = owner
end
ghost._onlostplayerlink = function(self)
    self._playerlink = nil
end
player.components.ghostlybond.ghost = ghost

local health = {
    currenthealth = 180,
    maxhealth = 180,
    externalabsorbmodifiers = modifier(),
    hud_updates = 0,
}
function health:IsDead()
    return self.currenthealth <= 0
end
function health:SetVal(value, cause, afflicter)
    local old_health = self.currenthealth
    local max_health = self.maxhealth
    ghost:PushEvent("pre_health_setval", { val = value, old_health = old_health })
    if value > max_health then
        value = max_health
    end
    self.currenthealth = value
    if old_health > 0 and value <= 0 then
        self.causeofdeath = afflicter or cause
    end
end
function health:SetPercent(percent, overtime, cause)
    self:SetVal(self.maxhealth * percent, cause)
    self:DoDelta(0, overtime, cause, true, nil, true)
end
function health:DoDelta(amount, overtime, cause, ignore_invincible, afflicter, ignore_absorb)
    assert(amount == 0 and overtime == true and ignore_invincible and afflicter == nil and ignore_absorb)
    self.hud_updates = self.hud_updates + 1
end
function health.OnSave(self)
    return { health = self.currenthealth }
end
function health.OnLoad(self, data)
    self.currenthealth = math.min(data.health, self.maxhealth)
end
ghost.components.health = health

ghost:ListenForEvent("pre_health_setval", function(_, data)
    local old_bonus = ghost.bonus_max_health
    if data.val > ghost.base_max_health then
        ghost.bonus_max_health = math.min(data.val - ghost.base_max_health, old_bonus)
    else
        ghost.bonus_max_health = 0
    end
    if ghost.bonus_max_health ~= old_bonus then
        ghost:PushEvent("pethealthbar_bonuschange", {
            old = old_bonus,
            new = ghost.bonus_max_health,
        })
    end
    health.maxhealth = ghost.base_max_health + ghost.bonus_max_health
end)

Wreath.InstallPlayer(player)
Wreath.InstallAbigail(ghost)
ghost:LinkToPlayer(player)
assert(health.maxhealth == 210 and health.currenthealth == 180)
assert(ghost.bonus_max_health == 30 and player.components.pethealthbar.max == 210)
assert(health.hud_updates == 1)

health:SetVal(170, "combat")
assert(health.currenthealth == 170 and health.maxhealth == 200)
assert(ghost.bonus_max_health == 20)
health:SetVal(188, "healing")
assert(health.currenthealth == 188 and health.maxhealth == 200)
assert(ghost.bonus_max_health == 20)

local saved = health:OnSave()
assert(saved.health == 188 and saved.rf_wreath_health == true)
ghost._playerlink = nil
health.maxhealth = 170
health.currenthealth = 170
health:OnLoad(saved)
ghost:LinkToPlayer(player)
assert(health.currenthealth == 188 and health.maxhealth == 200)
assert(ghost.bonus_max_health == 20 and player.components.pethealthbar.max == 200)

equipped = nil
player:PushEvent("unequip", { eslot = EQUIPSLOTS.HEAD })
assert(health.currenthealth == 170 and health.maxhealth == 170)
assert(ghost.bonus_max_health == 20)
equipped = wreath
player:PushEvent("equip", { eslot = EQUIPSLOTS.HEAD })
assert(health.currenthealth == 170 and health.maxhealth == 200)
assert(ghost.bonus_max_health == 20)

local reenter = true
ghost:ListenForEvent("pre_health_setval", function(_, data)
    if reenter then
        reenter = false
        health:SetVal(data.val, "nested")
    end
end)
health:SetVal(160, "combat")
assert(health.currenthealth == 160 and health.maxhealth == 190)
assert(ghost.bonus_max_health == 10)

health:SetVal(0, "combat")
assert(health.currenthealth == 0 and health.maxhealth == 150)
assert(ghost.bonus_max_health == 0)
print("Abigail native bonus health and wreath max-health behavior passed.")
