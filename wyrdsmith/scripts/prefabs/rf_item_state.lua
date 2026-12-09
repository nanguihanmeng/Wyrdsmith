local State = require("randomforge/equipment/identity_state")

local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddNetwork()
    inst:AddTag("CLASSIFIED")
    -- This ordered layout is shared by server and clients before pristine.
    inst._owner = net_entity(inst.GUID, "rf_item_state.owner", "rf_state_dirty")
    inst._code = net_byte(inst.GUID, "rf_item_state.code", "rf_state_dirty")
    inst._ruleset = net_byte(inst.GUID, "rf_item_state.ruleset", "rf_state_dirty")
    inst._refine = net_byte(inst.GUID, "rf_item_state.refine", "rf_state_dirty")
    inst._refine2 = net_byte(inst.GUID, "rf_item_state.refine2", "rf_state_dirty")
    inst._refine3 = net_byte(inst.GUID, "rf_item_state.refine3", "rf_state_dirty")
    inst._refine_slots = net_byte(inst.GUID, "rf_item_state.refine_slots", "rf_state_dirty")
    inst.entity:SetPristine()
    inst.persists = false
    inst:ListenForEvent("rf_state_dirty", State.Sync)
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
return Prefab("rf_item_state", fn)
