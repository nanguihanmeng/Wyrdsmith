local bank = "rf_slot_crystal"
local atlas = "images/inventoryimages/" .. bank .. ".xml"
local assets = {
    Asset("ANIM", "anim/" .. bank .. ".zip"),
    Asset("ATLAS", atlas),
    Asset("IMAGE", "images/inventoryimages/" .. bank .. ".tex"),
}

local function Crystal(slot, name, description)
    local prefab = bank .. "_" .. slot
    local key = string.upper(prefab)
    STRINGS.NAMES[key] = name
    STRINGS.CHARACTERS.GENERIC.DESCRIBE[key] = description

    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        MakeInventoryPhysics(inst)
        inst.AnimState:SetBank(bank)
        inst.AnimState:SetBuild(bank)
        inst.AnimState:SetRayTestOnBB(true)
        inst.AnimState:PlayAnimation(prefab)
        inst.pickupsound = "rock"
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then
            return inst
        end
        inst:AddComponent("inventoryitem")
        inst.components.inventoryitem.atlasname = atlas
        inst.components.inventoryitem.imagename = prefab
        inst:AddComponent("inspectable")
        inst.components.inspectable.description = description
        inst:AddComponent("stackable")
        inst.components.stackable.maxsize = TUNING.STACK_SIZE_SMALLITEM
        return inst
    end

    return Prefab(prefab, fn, assets)
end

return Crystal(2, "紫色开槽晶体", "淡紫色的光沿着晶体的棱面游走。"),
    Crystal(3, "橙金开槽晶体", "一道虹彩掠过了通透的晶心。")
