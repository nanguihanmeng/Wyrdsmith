local Rules = require("randomforge/meteors/rules")
local Catalog = require("randomforge/meteors/catalog")
local Speech = require("randomforge/meteors/speech")
local Terrain = require("randomforge/meteors/terrain")

local assets = { Asset("ANIM", "anim/rf_meteor.zip") }
local ore_assets = {
    Asset("ATLAS", Catalog.Atlas),
    Asset("IMAGE", "images/inventoryimages/rf_meteor.tex"),
}

local function AddInspection(inst, fallback)
    inst:AddComponent("inspectable")
    inst.components.inspectable.descriptionfn = function(target, viewer)
        local talker = viewer.components.talker
        local character = talker ~= nil and talker.speechproxy or viewer.prefab
        character = character ~= nil and string.lower(character) or nil
        if character == "wonkey" or viewer.prefab == "wonkey" then
            return nil -- Let native inspection produce monkey speech.
        end
        local lines = Speech[target.prefab]
        return lines ~= nil and lines[character] or fallback
    end
end

local function SetVisual(inst, stage)
    inst.AnimState:PlayAnimation(stage, stage ~= "break")
end

local function ShowCrack(inst)
    local fx = SpawnPrefab("collapse_small")
    if fx ~= nil then
        fx.Transform:SetPosition(inst.Transform:GetWorldPosition())
    end
    inst.SoundEmitter:PlaySound("dontstarve/common/destroy_stone")
end

local function family_at_rock(inst)
    local x, _, z = inst.Transform:GetWorldPosition()
    return Terrain.ClassifyAtPoint(TheWorld.Map, x, z, TheWorld:HasTag("shipwrecked"))
end

local function remove_broken_rock(inst)
    inst.rf_meteor_dropped = true
    inst.persists = false
    SetVisual(inst, "break")
    ShowCrack(inst)
    inst:DoTaskInTime(0.65, inst.Remove)
end

local function DropOre(inst)
    if inst.rf_meteor_dropped or inst.rf_meteor_loot == nil then
        return
    end
    -- Older pending records may have qualities but no terrain family.
    local family = inst.rf_meteor_family or family_at_rock(inst)
    if Catalog.Families[family] == nil then
        remove_broken_rock(inst)
        return
    end
    inst.rf_meteor_family = family
    local x, _, z = inst.Transform:GetWorldPosition()
    local drop_x, drop_z = Terrain.FindDropPoint(TheWorld.Map, x, z, inst)
    if drop_x == nil then
        inst:DoTaskInTime(1, DropOre)
        return
    end
    local counts, drops = {}, {}
    for _, quality in ipairs(inst.rf_meteor_loot) do
        counts[quality] = (counts[quality] or 0) + 1
    end
    for quality = 1, 3 do
        if counts[quality] ~= nil then
            local ore = SpawnPrefab(Catalog.OrePrefab(family, quality))
            if ore == nil then
                for _, staged in ipairs(drops) do
                    staged:Remove()
                end
                inst:DoTaskInTime(1, DropOre)
                return
            end
            ore.components.stackable:SetStackSize(counts[quality])
            drops[#drops + 1] = ore
        end
    end
    remove_broken_rock(inst)
    for _, ore in ipairs(drops) do
        ore.Transform:SetPosition(drop_x, 0, drop_z)
        ore.components.inventoryitem:OnDropped(true)
    end
end

local function FinishMining(inst)
    if inst.rf_meteor_loot ~= nil then
        return
    end
    inst.components.workable:SetWorkable(false)
    inst:AddTag("NOCLICK")
    inst.Physics:SetActive(false)
    inst.rf_meteor_family = family_at_rock(inst)
    if inst.rf_meteor_family == nil then
        remove_broken_rock(inst)
        return
    end
    inst.rf_meteor_loot = Rules.RollLoot()
    DropOre(inst)
end

local function OnWork(inst, worker, left)
    local stage = Rules.StageForHits(Rules.RequiredHits - left)
    if stage ~= inst.rf_meteor_stage and stage ~= "break" then
        inst.rf_meteor_stage = stage
        SetVisual(inst, stage)
        ShowCrack(inst)
    end
end

local function SetFamily(inst, family)
    if Catalog.Families[family] ~= nil then
        inst.rf_meteor_family = family
    end
end

local function OnSave(inst, data)
    data.family = inst.rf_meteor_family
    data.landing_day = inst.rf_meteor_landing_day
    data.hits = Rules.RequiredHits - inst.components.workable:GetWorkLeft()
    data.loot = inst.rf_meteor_loot
end

local function OnLoad(inst, data)
    data = data or {}
    inst.rf_meteor_landing_day = data.landing_day
    SetFamily(inst, data.family)
    local hits = math.floor(math.clamp(tonumber(data.hits) or 0, 0, Rules.RequiredHits))
    inst.rf_meteor_stage = Rules.StageForHits(hits)
    local loot = hits >= Rules.RequiredHits and Rules.LoadLoot(data) or nil
    if loot ~= nil then
        inst.rf_meteor_loot = loot
        inst.components.workable:SetWorkLeft(0)
        inst.components.workable:SetWorkable(false)
        inst:AddTag("NOCLICK")
        inst.Physics:SetActive(false)
        inst:DoTaskInTime(0, DropOre)
    else
        if hits >= Rules.RequiredHits then
            hits = Rules.RequiredHits - 1
        end
        inst.components.workable:SetWorkLeft(Rules.RequiredHits - hits)
        inst.rf_meteor_stage = Rules.StageForHits(hits)
        SetVisual(inst, inst.rf_meteor_stage)
    end
end

local function Rock()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddSoundEmitter()
    inst.entity:AddNetwork()
    MakeObstaclePhysics(inst, 1)
    inst.AnimState:SetBank(Catalog.Bank)
    inst.AnimState:SetBuild(Catalog.Bank)
    inst.AnimState:SetRayTestOnBB(true)
    SetVisual(inst, "full")
    inst:AddTag("rf_celestial_meteor")
    inst:AddTag("mineral")
    inst:AddTag("meteor_protection")
    inst:AddTag("MINE_workable")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end

    inst.rf_meteor_stage = "full"
    AddInspection(inst, "金色石壳下有几道很深的裂缝。")
    inst:AddComponent("workable")
    local workable = inst.components.workable
    workable:SetWorkAction(ACTIONS.MINE)
    workable:SetMaxWork(Rules.RequiredHits)
    workable:SetWorkLeft(Rules.RequiredHits)
    workable:SetOnWorkCallback(OnWork)
    workable:SetOnFinishCallback(FinishMining)
    local native_work = workable.WorkedBy_Internal
    workable.WorkedBy_Internal = function(self, worker)
        if inst.rf_meteor_worker ~= nil and worker == inst.rf_meteor_worker and self:CanBeWorked() then
            inst.rf_meteor_worker = nil
            native_work(self, worker, 1)
        end
    end
    -- World effects can invoke these directly without going through a player's MINE action.
    workable.Destroy = function() end
    workable.WorkedBy = function() end
    inst.SetMeteorFamily = SetFamily
    inst.OnSave = OnSave
    inst.OnLoad = OnLoad
    local scheduler = TheWorld.components.rf_meteor_scheduler
    if scheduler ~= nil then
        scheduler:Track(inst)
    end
    return inst
end

local function Ore(prefab, description)
    return function()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        MakeInventoryPhysics(inst)
        inst.AnimState:SetBank(Catalog.Bank)
        inst.AnimState:SetBuild(Catalog.Bank)
        inst.AnimState:SetRayTestOnBB(true)
        inst.AnimState:PlayAnimation(prefab)
        inst.pickupsound = "rock"
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then
            return inst
        end
        inst:AddComponent("inventoryitem")
        inst.components.inventoryitem.atlasname = Catalog.Atlas
        inst.components.inventoryitem.imagename = prefab
        inst:AddComponent("stackable")
        inst.components.stackable.maxsize = TUNING.STACK_SIZE_SMALLITEM
        AddInspection(inst, description)
        return inst
    end
end

local function Strike()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.AnimState:SetBank("meteor")
    inst.AnimState:SetBuild("meteor")
    inst.AnimState:PlayAnimation("crash")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:DoTaskInTime(1, inst.Remove)
    return inst
end

local prefabs = {
    Prefab(Catalog.Rock, Rock, assets, { "collapse_small" }),
    Prefab("rf_meteor_strike", Strike, { Asset("ANIM", "anim/meteor.zip") }),
}
for family, data in pairs(Catalog.Families) do
    for tier, name in ipairs(data[2]) do
        local prefab = Catalog.OrePrefab(family, tier)
        STRINGS.NAMES[string.upper(prefab)] = Catalog.OreNamePrefix(tier) .. name
        prefabs[#prefabs + 1] = Prefab(prefab, Ore(prefab, data[3][tier]), ore_assets)
    end
end
STRINGS.NAMES[string.upper(Catalog.Rock)] = "珍贵的天外陨石"
return unpack(prefabs)
