local Data = require("randomforge/history/history_data")
local Catalog = require("randomforge/history/boss_catalog")
local Durability = require("randomforge/equipment/durability")
local HistoryState = require("randomforge/history/history_state")
local History = Class(function(self, inst)
    self.inst = inst
    self.record = nil
    self.quarantine = nil
end)
function History:Publish()
    local id = self.inst.components.rf_identity
    if not id or not id:IsAssigned() or id:IsQuarantined() then
        return
    end
    local count = Durability.ReforgeCount(id.record)
    local terminal = id.record.terminal_forge == true
    local status = terminal and "terminal" or self.quarantine and "unavailable" or self.record and "known" or "unknown"
    local record = terminal and self:OnSave() or self.record
    HistoryState.Publish(self.inst, record, status, count > 0 and count or nil)
end
function History:Capture(player)
    if self.record or self.quarantine then
        return false
    end
    local id = self.inst.components.rf_identity
    if not id or not id:IsAssigned() or id:IsQuarantined() or id.record.terminal_forge then
        return false
    end
    local name = player and type(player.userid) == "string" and player.userid ~= "" and player:GetDisplayName() or nil
    local cycles = TheWorld.state and TheWorld.state.cycles
    self.record = Data.New(name, type(cycles) == "number" and cycles + 1 or nil, true)
    local userid = player and player.userid
    self.record.forger_id = Data.ValidForgerID(userid) and userid or nil
    self:Publish()
    return true
end
function History:AddBoss(key)
    if not Catalog.names[key] or self.quarantine then
        return false
    end
    local id = self.inst.components.rf_identity
    if not id or not id:IsAssigned() or id:IsQuarantined() then
        return false
    end
    local adapter = require("randomforge/equipment/quality_rules").Adapter(self.inst.prefab)
    if adapter ~= "weapon" and adapter ~= "hybrid" then
        return false
    end
    local r = Data.AddKill(self.record, key)
    if not r then
        return false
    end
    self.record = r
    self:Publish()
    return true
end
function History:OnSave()
    local saved = self.quarantine and require("randomforge/equipment/quality_rules").Copy(self.quarantine)
        or Data.Copy(self.record)
    local identity = self.inst.components.rf_identity
    if saved and identity and identity.record and identity.record.terminal_forge then
        saved.forger, saved.day, saved.forger_id = nil, nil, nil
    end
    return saved
end
function History:OnLoad(data)
    self.record = nil
    self.quarantine = nil
    if data ~= nil then
        if Data.Validate(data) then
            self.record = Data.Copy(data)
        else
            self.quarantine = type(data) == "table" and require("randomforge/equipment/quality_rules").Copy(data)
                or { schema = "quarantine", payload = data }
        end
    end
    self:Publish()
end
function History:LoadPostPass()
    self:Publish()
end
function History:OnRemoveFromEntity()
    local s = self.inst._rf_history_entity
    if s and s:IsValid() then
        s:Remove()
    end
end
return History
