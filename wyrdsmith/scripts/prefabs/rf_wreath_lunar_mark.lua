local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.persists = false
    -- Debuffable serializes linked debuffs separately from the world entity list.
    inst.GetSaveRecord = function() end
    inst:AddComponent("debuff")
    require("randomforge/equipment/wreath_lunar_mark").Install(inst)
    return inst
end

return Prefab("rf_wreath_lunar_mark", fn)
