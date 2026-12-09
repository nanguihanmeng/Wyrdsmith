local Reforge = require("randomforge/refinement/reforge")
local Rules = require("randomforge/equipment/quality_rules")
local BossHistory = require("randomforge/history/boss_history")

local function add_boss(entry, key)
    return Reforge.AddBoss(entry.record, key)
end

local Recovery = Class(function(self, world)
    self.inst = world
    self.pending = {}
end)

local function place(world, entry)
    local item
    local ok, placed = pcall(function()
        item = SpawnPrefab(Reforge.prefab)
        if item == nil or not item:SetForgeRecord(entry.record) then
            return false
        end
        local x, z = entry.x, entry.z
        if not world.Map:IsPassableAtPoint(x, 0, z) and not world.Map:IsOceanAtPoint(x, 0, z) then
            local nearby = FindNearbyLand(Vector3(x, 0, z))
            if nearby ~= nil then
                x, z = nearby.x, nearby.z
            else
                local y
                x, y, z = world.components.playerspawner:GetAnySpawnPoint()
            end
        end
        item.Transform:SetPosition(x, 0, z)
        item.components.inventoryitem:OnDropped(false)
        return item:IsValid()
    end)
    if ok and placed then
        BossHistory.TransferWeapon(entry, item)
        return true
    end
    if item ~= nil and item:IsValid() then
        item:Remove()
    end
    return false
end

function Recovery:Flush()
    if self.flushing then
        return
    end
    self.flushing = true
    for index = #self.pending, 1, -1 do
        local entry = self.pending[index]
        if (entry.source == nil or not entry.source:IsValid()) and place(self.inst, entry) then
            table.remove(self.pending, index)
        end
    end
    self.flushing = nil
    if #self.pending == 0 and self.retry ~= nil then
        self.retry:Cancel()
        self.retry = nil
    end
end

function Recovery:Schedule()
    if #self.pending > 0 and self.retry == nil then
        self.retry = self.inst:DoPeriodicTask(2, function()
            self:Flush()
        end)
    end
end

function Recovery:Recover(source, record, position, deferred)
    local entry = { record = record, x = position.x, z = position.z, AddForgeBoss = add_boss }
    self.pending[#self.pending + 1] = entry
    BossHistory.TransferWeapon(source, entry)
    if deferred then
        entry.source = source
        source.persists = false
        source:ListenForEvent("onremove", function()
            self.inst:DoTaskInTime(0, function()
                self:Flush()
            end)
        end)
    end
    self:Flush()
    self:Schedule()
end

function Recovery:OnSave()
    if #self.pending == 0 then
        return nil
    end
    local pending = {}
    for index, entry in ipairs(self.pending) do
        pending[index] = { record = Rules.Copy(entry.record), x = entry.x, z = entry.z }
    end
    return { pending = pending }
end

local function coordinate(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function Recovery:OnLoad(data)
    if type(data.pending) ~= "table" then
        return
    end
    for _, entry in ipairs(data.pending or {}) do
        if
            type(entry) == "table"
            and Reforge.Validate(entry.record)
            and coordinate(entry.x)
            and coordinate(entry.z)
        then
            entry.AddForgeBoss = add_boss
            self.pending[#self.pending + 1] = entry
        end
    end
    self:Schedule()
end

return Recovery
