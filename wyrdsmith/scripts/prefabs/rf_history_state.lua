local State = require("randomforge/history/history_state")
local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddNetwork()
    inst:AddTag("CLASSIFIED")
    -- New independent carrier; the original identity carrier's layout is intact.
    inst._owner = net_entity(inst.GUID, "rf_history.owner", "rf_history_dirty")
    inst._payload = net_string(inst.GUID, "rf_history.payload", "rf_history_dirty")
    inst.entity:SetPristine()
    inst.persists = false
    inst:ListenForEvent("rf_history_dirty", State.Sync)
    inst:ListenForEvent("onremove", State.Remove)
    inst.OnEntityReplicated = function()
        State.Sync(inst)
        inst:DoTaskInTime(0, State.Sync)
    end
    if not TheWorld.ismastersim then
        return inst
    end
    inst.SetOwner = State.SetOwner
    return inst
end
return Prefab("rf_history_state", fn)
