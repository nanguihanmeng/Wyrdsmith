local Rules = require("randomforge/meteors/rules")
local Catalog = require("randomforge/meteors/catalog")
local Terrain = require("randomforge/meteors/terrain")

local IMPACT_DELAY = 0.33
local RETRY_DELAY = 15

local Scheduler = Class(function(self, inst)
    self.inst = inst
    self.active = {}
    self.last_day = 0
    self.task = nil
    self.ready = false
    inst:WatchWorldState("isnight", function(_, night)
        if self.ready then
            self:OnNightChanged(night)
        end
    end)
    inst:DoTaskInTime(0, function()
        self.ready = true
        local day = self:GetDay()
        if not self.loaded and inst.state.isnight then
            self.last_day = day
        elseif inst.state.isnight and self.retry_day == day then
            self:TryLanding(day)
        end
    end)
end)

function Scheduler:GetDay()
    return (self.inst.state.cycles or 0) + 1
end

function Scheduler:Track(rock)
    if not self.active[rock] then
        self.active[rock] = true
        self.inst:ListenForEvent("onremove", function()
            self.active[rock] = nil
        end, rock)
    end
end

function Scheduler:IsActive(rock)
    return rock:IsValid() and rock.rf_meteor_loot == nil and not rock.rf_meteor_dropped
end

function Scheduler:CountActive()
    local count = 0
    for rock in pairs(self.active) do
        if self:IsActive(rock) then
            count = count + 1
        end
    end
    return count
end

function Scheduler:FinishAttempt()
    self.retry_day = nil
    if self.task ~= nil then
        self.task:Cancel()
        self.task = nil
    end
end

function Scheduler:OnNightChanged(night)
    if not night then
        self:FinishAttempt()
        return
    end
    local day = self:GetDay()
    if day <= self.last_day or not Rules.IsScheduledDay(day) then
        return
    end
    self.last_day = day
    if self:CountActive() >= Rules.MaxActive then
        return
    end
    self.retry_day = day
    self:TryLanding(day)
end

function Scheduler:Retry(day)
    self.task = self.inst:DoTaskInTime(RETRY_DELAY, function()
        self.task = nil
        self:TryLanding(day)
    end)
end

function Scheduler:TryLanding(day)
    if
        self.retry_day ~= day
        or self:GetDay() ~= day
        or not self.inst.state.isnight
        or self:CountActive() >= Rules.MaxActive
    then
        self:FinishAttempt()
        return
    end
    local shipwrecked = self.inst:HasTag("shipwrecked")
    local point = Terrain.FindLanding(self.inst.Map, shipwrecked)
    if point == nil then
        self:Retry(day)
        return
    end
    local fx = SpawnPrefab("rf_meteor_strike")
    if fx ~= nil then
        fx.Transform:SetPosition(point.x, 0, point.z)
    end
    self.task = self.inst:DoTaskInTime(IMPACT_DELAY, function()
        self.task = nil
        if self.retry_day ~= day or self:GetDay() ~= day or not self.inst.state.isnight then
            self:FinishAttempt()
            return
        end
        local verified, region = Terrain.ClassifyAtPoint(self.inst.Map, point.x, point.z, shipwrecked)
        if
            verified ~= point.family
            or region ~= point.region
            or not Terrain.IsSafe(self.inst.Map, point.x, point.z)
        then
            self:Retry(day)
            return
        end
        if self:CountActive() >= Rules.MaxActive then
            self:FinishAttempt()
            return
        end
        local rock = SpawnPrefab(Catalog.Rock)
        if rock == nil then
            self:Retry(day)
            return
        end
        rock.Transform:SetPosition(point.x, 0, point.z)
        rock:SetMeteorFamily(point.family)
        rock.rf_meteor_landing_day = day
        self:Track(rock)
        self:FinishAttempt()
        rock.SoundEmitter:PlaySound("dontstarve/common/meteor_impact")
        local dust = SpawnPrefab("collapse_small")
        if dust ~= nil then
            dust.Transform:SetPosition(point.x, 0, point.z)
        end
        self.inst:PushEvent("rf_meteor_landed", { day = day, family = point.family, region = point.region })
    end)
end

function Scheduler:OnSave()
    return { last_day = self.last_day, retry_day = self.retry_day }
end

function Scheduler:OnLoad(data)
    self.loaded = true
    self.last_day = data.last_day or 0
    self.retry_day = data.retry_day
end

return Scheduler
