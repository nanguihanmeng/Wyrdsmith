local assets = {
    Asset("ANIM", "anim/rf_forge_ledger.zip"),
    Asset("ATLAS", "images/inventoryimages/rf_forge_ledger.xml"),
    Asset("IMAGE", "images/inventoryimages/rf_forge_ledger.tex"),
}

local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    MakeInventoryPhysics(inst)
    MakeInventoryFloatable(inst, "small", 0.05, 0.85)
    inst:AddTag("book")
    inst:AddTag("bookcabinet_item")
    inst.AnimState:SetBank("rf_forge_ledger")
    inst.AnimState:SetBuild("rf_forge_ledger")
    inst.AnimState:PlayAnimation("idle")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:AddComponent("inspectable")
    inst:AddComponent("inventoryitem")
    inst.components.inventoryitem.atlasname = "images/inventoryimages/rf_forge_ledger.xml"
    return inst
end

return Prefab("rf_forge_ledger", fn, assets)
