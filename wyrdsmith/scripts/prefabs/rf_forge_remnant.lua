local Reforge = require("randomforge/refinement/reforge")
local Rules = require("randomforge/equipment/quality_rules")
local History = require("randomforge/history/history_data")
local HistoryState = require("randomforge/history/history_state")
local Durability = require("randomforge/equipment/durability")
local atlas = "images/inventoryimages/rf_forge_remnant.xml"
local assets = {
    Asset("ANIM", "anim/rf_forge_remnant.zip"),
    Asset("ATLAS", atlas),
    Asset("IMAGE", "images/inventoryimages/rf_forge_remnant.tex"),
}

local function publish_history(inst)
    local record = inst._rf_forge_record.history
    local count = Durability.ReforgeCount(inst._rf_forge_record.identity)
    local terminal = inst._rf_forge_record.identity.terminal_forge == true
    if not terminal and record == nil and count == 0 then
        return
    end
    local known = History.Validate(record)
    local status = terminal and "terminal" or known and "known" or record == nil and "unknown" or "unavailable"
    if terminal and known then
        record = History.Copy(record)
        record.forger, record.day = nil, nil
    end
    HistoryState.Publish(inst, known and record or nil, status, count > 0 and count or nil)
end

local function set_record(inst, record)
    if inst._rf_forge_record ~= nil or not Reforge.Validate(record) then
        return false
    end
    inst._rf_forge_record = Rules.Copy(record)
    local q, s = record.identity.quality, record.identity.strength
    local image = "rf_forge_remnant_" .. Reforge.Tier(q)
    inst._rf_remnant_source:set(record.prefab)
    inst._rf_remnant_code:set(Rules.Encode(q, s))
    inst.AnimState:PlayAnimation(image, true)
    inst.components.inventoryitem:ChangeImageName(image)
    publish_history(inst)
    return true
end

local function add_boss(inst, key)
    if inst._rf_forge_record == nil or not Reforge.AddBoss(inst._rf_forge_record, key) then
        return false
    end
    publish_history(inst)
    return true
end

local function on_save(inst, data)
    data.forge = Rules.Copy(inst._rf_forge_record)
end

local function on_load(inst, data)
    if data ~= nil then
        set_record(inst, data.forge)
    end
end

local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    MakeInventoryPhysics(inst)
    MakeInventoryFloatable(inst, "small", 0.05, 0.85)
    inst:AddTag("nocrafting")
    inst.AnimState:SetBank(Reforge.prefab)
    inst.AnimState:SetBuild(Reforge.prefab)
    inst.AnimState:PlayAnimation("rf_forge_remnant_1", true)
    inst._rf_remnant_source = net_string(inst.GUID, "rf_remnant.source", "randomforge_dirty")
    inst._rf_remnant_code = net_byte(inst.GUID, "rf_remnant.code", "randomforge_dirty")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:AddComponent("inspectable")
    inst:AddComponent("inventoryitem")
    inst.components.inventoryitem.atlasname = atlas
    inst.components.inventoryitem.imagename = "rf_forge_remnant_1"
    inst.SetForgeRecord = set_record
    inst.AddForgeBoss = add_boss
    inst.OnSave = on_save
    inst.OnLoad = on_load
    return inst
end

return Prefab(Reforge.prefab, fn, assets, { "rf_history_state" })
