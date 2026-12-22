local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.persists = false
    inst:AddComponent("debuff")
    require("randomforge/equipment/wreath_lunar_mark").Install(inst)
    return inst
end

return Prefab("rf_wreath_lunar_mark", fn)
