local Data = require("randomforge/history/history_data")
local Durability = require("randomforge/equipment/durability")
local M = {}
function M.Unbind(s)
    local old = s._history_owner
    if old then
        if s._owner_removed then
            s:RemoveEventCallback("onremove", s._owner_removed, old)
        end
        if old._rf_history_entity == s then
            old._rf_history_entity = nil
            if old:IsValid() then
                old:PushEvent("randomforge_history_dirty")
            end
        end
    end
    s._history_owner = nil
    s._owner_removed = nil
end
function M.Sync(s)
    if not s:IsValid() then
        return
    end
    local owner = s._direct_owner or s._owner:value()
    if owner and owner:IsValid() then
        if s._history_owner ~= owner then
            M.Unbind(s)
            s._history_owner = owner
            s._owner_removed = function()
                if s:IsValid() then
                    s:Remove()
                end
            end
            s:ListenForEvent("onremove", s._owner_removed, owner)
        end
        owner._rf_history_entity = s
        if s._retry then
            s._retry:Cancel()
            s._retry = nil
        end
        s._attempts = 0
        owner:PushEvent("randomforge_history_dirty")
    elseif s._retry == nil and (s._attempts or 0) < 30 then
        M.Unbind(s)
        s._attempts = (s._attempts or 0) + 1
        s._retry = s:DoTaskInTime(0.1, function()
            s._retry = nil
            M.Sync(s)
        end)
    end
end
function M.SetOwner(s, owner)
    s._direct_owner = owner
    s._owner:set(owner)
    s.entity:SetParent(owner.entity)
    M.Sync(s)
end
function M.Remove(s)
    if s._retry then
        s._retry:Cancel()
        s._retry = nil
    end
    M.Unbind(s)
    s._direct_owner = nil
end
function M.Publish(item, record, status, reforges)
    local s = item._rf_history_entity
    if not s or not s:IsValid() then
        s = SpawnPrefab("rf_history_state")
        if s then
            s:SetOwner(item)
        end
    end
    if not s then
        return
    end
    if record and record.forger_id ~= nil then
        record = Data.Copy(record)
        if record then
            record.forger_id = nil
        else
            status = "unavailable"
        end
    end
    local encoded = json.encode({ status = status, record = record, reforges = reforges })
    if #encoded > 8192 then
        encoded = json.encode({ status = "unavailable", reforges = reforges })
    end
    if s._payload:value() ~= encoded then
        s._payload:set(encoded)
        item:PushEvent("randomforge_history_dirty")
    end
end
function M.Read(item)
    if not item or not item:IsValid() then
        return nil, "unknown"
    end
    local s = item._rf_history_entity
    if not s or not s:IsValid() or s._history_owner ~= item then
        return nil, "unknown"
    end
    local payload = s._payload:value()
    if type(payload) ~= "string" or #payload > 8192 then
        return nil, "unavailable"
    end
    if payload == "" then
        return nil, "unknown"
    end
    local ok, value = pcall(json.decode, payload)
    if not ok or type(value) ~= "table" then
        return nil, "unavailable"
    end
    local reforges = Durability.ValidReforgeCount(value.reforges) and value.reforges or nil
    if value.status == "terminal" then
        local copied = Data.Validate(value.record) and Data.Copy(value.record) or nil
        if copied then
            copied.forger, copied.day = nil, nil
        end
        return copied, "terminal", reforges
    end
    if value.status ~= "known" then
        return nil, value.status == "unknown" and "unknown" or "unavailable", reforges
    end
    if not Data.Validate(value.record) then
        return nil, "unavailable", reforges
    end
    return Data.Copy(value.record), "known", reforges
end
return M
