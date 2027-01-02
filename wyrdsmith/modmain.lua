-- Wyrdsmith 命运锻造师 · 正式源码维护入口
-- 从正式源码库维护下一版。发行版号只改相邻 modinfo.lua 的 version，规则/存档版本由各自模块管理。
-- 下列 require 是实际主入口。服务端存档见 scripts/components 与各 prefab 的 OnSave/OnLoad。
-- 制作和终局铸造见 crafting/；品质、属性、耐久及升级规则见 equipment/。
-- 陨石调度、矿系、台词和地形见 meteors/；地面动画与矿物图集从 prefabs/rf_meteor.lua 加载。
-- 暗影操控器开槽与精炼、炼金引擎复铸见 refinement/；晶体和玉佩资产由各自 prefab 声明。
-- 履历与猎迹见 history/；悬停、公告、槽位图标和逆天特效见 presentation/。
-- 现世神兵录从 history/ledger_book.lua 注册，跨界结果见 ledger_transport.lua，存档见 rf_forge_ledger 组件。
-- 第三方装备启用条件见 compat/workshop_equipment.lua；升格事件从 history/boss_history.lua 接入。
-- 客户端精炼面板见 scripts/screens/rf_meteor_refine.lua，专服结果由对应动作的 RPC 返回。

local G = GLOBAL
local Language = G.require("randomforge/language")
Language.Configure(type(GetModConfigData) == "function" and GetModConfigData("language"))
local Rules = G.require("randomforge/equipment/quality_rules")
local Crafting = G.require("randomforge/crafting/crafting")
local Upgrade = G.require("randomforge/equipment/upgrade_identity")
local Cosmetics = G.require("randomforge/presentation/cosmetics")
local CoverageEffect = G.require("randomforge/equipment/coverage_effect")
local Wreath = G.require("randomforge/equipment/wraith_wreath")
local EndgameSets = G.require("randomforge/equipment/endgame_sets")
local ShieldBloodOverlay = G.require("randomforge/presentation/voidcloth_shield_blood_overlay")
local Lighter = G.require("randomforge/equipment/willow_lighter")
local LighterRecipe = G.require("randomforge/crafting/lighter_recipe")
local WreathRecipe = G.require("randomforge/crafting/wreath_recipe")
local LighterFuel = G.require("randomforge/equipment/lighter_fuel")
local LighterBernie = G.require("randomforge/equipment/lighter_bernie")
local InstallLighterAura = G.require("randomforge/presentation/lighter_aura")
local BossHistory = G.require("randomforge/history/boss_history")
AddPrefabPostInit("world", BossHistory.InstallWorld)
local BossCatalog = G.require("randomforge/history/boss_catalog")
local DisplayState = G.require("randomforge/presentation/display_state")
local Announcements = G.require("randomforge/presentation/announcements")
local Terminal = G.require("randomforge/crafting/terminal_forge")
local MedalTerminal = G.require("randomforge/compat/medal_terminal_forge")
local Reforge = G.require("randomforge/refinement/reforge")
local WorkshopEquipment = G.require("randomforge/compat/workshop_equipment")
local Meteor = G.require("randomforge/meteors/registration")
local InstallMeteorSurvey = G.require("randomforge/meteors/survey_actions")
local MeteorRefine = G.require("randomforge/refinement/meteor_refinement")
local RegisterRefinementActions = G.require("randomforge/refinement/register_actions")
local LedgerBook = G.require("randomforge/history/ledger_book")

PrefabFiles = { "rf_item_state", "rf_ultimate_fx", "rf_history_state", "rf_display_state", Reforge.prefab }
PrefabFiles[#PrefabFiles + 1] = "rf_lighter_fx"
PrefabFiles[#PrefabFiles + 1] = "rf_meteor_embers_fx"
PrefabFiles[#PrefabFiles + 1] = "rf_wreath_forcefieldfx"
PrefabFiles[#PrefabFiles + 1] = "rf_wreath_lunar_mark"
PrefabFiles[#PrefabFiles + 1] = LedgerBook.prefab
if not G.TheNet:IsDedicated() then
    Assets = {
        Asset("ATLAS", "images/rf_slot_dots.xml"),
        Asset("IMAGE", "images/rf_slot_dots.tex"),
        Asset("ATLAS", "images/rf_borrowed_time_clock.xml"),
        Asset("IMAGE", "images/rf_borrowed_time_clock.tex"),
        Asset("SOUNDPACKAGE", "sound/wyrdsmith_lighter.fev"),
        Asset("SOUND", "sound/wyrdsmith_lighter.fsb"),
    }
end
if
    G.ACTIONS ~= nil
    and G.ACTIONS.MINE ~= nil
    and G.ACTIONS.LOOKAT ~= nil
    and type(AddClientModRPCHandler) == "function"
then
    PrefabFiles[#PrefabFiles + 1] = "rf_meteor"
    PrefabFiles[#PrefabFiles + 1] = "rf_slot_crystal"
    for slot = 2, 3 do
        RegisterInventoryItemAtlas("images/inventoryimages/rf_slot_crystal.xml", "rf_slot_crystal_" .. slot .. ".tex")
    end
    Meteor.Install({
        AddPrefabPostInit = AddPrefabPostInit,
        RegisterInventoryItemAtlas = RegisterInventoryItemAtlas,
        AddClientModRPCHandler = AddClientModRPCHandler,
        GetClientModRPC = GetClientModRPC,
        SendModRPCToClient = SendModRPCToClient,
        AddShardModRPCHandler = AddShardModRPCHandler,
        GetShardModRPC = GetShardModRPC,
        SendModRPCToShard = SendModRPCToShard,
    })
    InstallMeteorSurvey({
        AddAction = AddAction,
        AddComponentAction = AddComponentAction,
        AddStategraphActionHandler = AddStategraphActionHandler,
        AddModRPCHandler = AddModRPCHandler,
        AddClientModRPCHandler = AddClientModRPCHandler,
        AddShardModRPCHandler = AddShardModRPCHandler,
        GetModRPC = GetModRPC,
        GetClientModRPC = GetClientModRPC,
        GetShardModRPC = GetShardModRPC,
        SendModRPCToServer = SendModRPCToServer,
        SendModRPCToClient = SendModRPCToClient,
        SendModRPCToShard = SendModRPCToShard,
    })
    if not G.TheNet:IsDedicated() then
        AddClassPostConstruct("screens/mapscreen", G.require("randomforge/presentation/meteor_survey_map").Attach)
        Assets[#Assets + 1] = Asset("ATLAS", "images/rf_meteor_map_marker.xml")
        Assets[#Assets + 1] = Asset("IMAGE", "images/rf_meteor_map_marker.tex")
    end
end

RegisterRefinementActions(G, Reforge, MeteorRefine, {
    AddAction = AddAction,
    RegisterInventoryItemAtlas = RegisterInventoryItemAtlas,
    AddPrefabPostInit = AddPrefabPostInit,
    AddComponentAction = AddComponentAction,
    AddStategraphActionHandler = AddStategraphActionHandler,
    AddModRPCHandler = AddModRPCHandler,
    AddClientModRPCHandler = AddClientModRPCHandler,
    SendModRPCToClient = SendModRPCToClient,
    SendModRPCToServer = SendModRPCToServer,
    GetClientModRPC = GetClientModRPC,
    GetModRPC = GetModRPC,
})
AddPrefabPostInit("player_classified", function(inst)
    ShieldBloodOverlay.InstallClassified(inst)
    inst.rf_borrowed_window = G.net_byte(inst.GUID, "rf_borrowed_time.window", "rf_borrowed_time_windowdirty")
    if not G.TheWorld.ismastersim then
        inst:ListenForEvent("rf_borrowed_time_windowdirty", function(classified)
            local owner = classified.entity:GetParent()
            if owner ~= nil and owner == G.ThePlayer then
                owner:PushEvent("rf_borrowed_time_windowdirty")
            end
        end)
    end
end)
for _, prefab in G.ipairs({ "pocketwatch_warp", "pocketwatch_heal" }) do
    AddPrefabPostInit(prefab, function(inst)
        if not G.TheWorld.ismastersim then
            return
        end
        local watch = inst.components.pocketwatch
        local cast = watch.CastSpell
        watch.CastSpell = function(component, doer, ...)
            local protection = doer ~= nil and doer.components.rf_borrowed_time or nil
            if protection ~= nil then
                protection:ExpireDue()
            end
            local success, reason = cast(component, doer, ...)
            if success and protection ~= nil then
                if inst.prefab == "pocketwatch_heal" then
                    protection:ResolveWatch(true)
                elseif doer.sg ~= nil then
                    -- The post-warp state emits this destination on landing. A successful cast alone is not enough.
                    protection.backstep = doer.sg.statemem.warpback
                end
            end
            return success, reason
        end
    end)
end
if type(AddRecipe2) == "function" then
    LighterRecipe.Register(AddRecipe2, G.Ingredient, G.TECH.MAGIC_THREE, G.STRINGS)
    WreathRecipe.Register(AddRecipe2, G.Ingredient, G.TECH.MAGIC_THREE, G.STRINGS)
    Terminal.Register(AddRecipe2, G.Ingredient, G.TECH.VAULT_REFINE_ONE, G.STRINGS)
    AddPrefabPostInit("researchlab3", function(inst)
        inst:AddTag(LighterRecipe.station_tag)
    end)
    AddPrefabPostInit("vault_refiner_pedestal", function(inst)
        inst:AddTag(Terminal.station_tag)
    end)
end
-- Pass the mod environment functions explicitly; the module cannot rely on
-- rawget(_G) seeing the modmain environment.
DisplayState.Init({
    AddModRPCHandler = AddModRPCHandler,
    AddClientModRPCHandler = AddClientModRPCHandler,
})
local announcements_ok = Announcements.Init({
    AddClientModRPCHandler = AddClientModRPCHandler,
    AddShardModRPCHandler = AddShardModRPCHandler,
    GetClientModRPC = GetClientModRPC,
    GetShardModRPC = GetShardModRPC,
    SendModRPCToClient = SendModRPCToClient,
    SendModRPCToShard = SendModRPCToShard,
})
if announcements_ok then
    Crafting.SetAnnouncementSink(Announcements.Publish)
end
AddPrefabPostInit("shadowtentacle", function(inst)
    if G.TheWorld.ismastersim then
        CoverageEffect.OnSpawn(inst)
        BossHistory.OnTentacle(inst)
    end
end)
for prefab in G.pairs(BossCatalog.profiles) do
    AddPrefabPostInit(prefab, function(inst)
        if G.TheWorld.ismastersim then
            BossHistory.Install(inst)
        end
    end)
end
AddPrefabPostInit("twinmanager", function(inst)
    if G.TheWorld.ismastersim then
        BossHistory.InstallManager(inst)
    end
end)

local enabled_mods = G.KnownModIndex and G.KnownModIndex:GetModsToLoad() or {}
local workshop_equipment, workshop_groups = WorkshopEquipment.Register(enabled_mods)
if type(AddRecipe2) == "function" then
    -- All mod recipes are loaded by world creation, including server mods that
    -- the client enabled temporarily. Register before player_classified builds
    -- its network fields from AllRecipes.
    AddPrefabPostInit("world", function()
        MedalTerminal.Register(AddRecipe2, G.Ingredient, G.TECH.VAULT_REFINE_ONE, G.STRINGS, workshop_groups)
    end)
end
LedgerBook.Register({
    AddAction = AddAction,
    AddClientModRPCHandler = AddClientModRPCHandler,
    AddComponentAction = AddComponentAction,
    AddModRPCHandler = AddModRPCHandler,
    AddPrefabPostInit = AddPrefabPostInit,
    AddRecipe2 = AddRecipe2,
    AddShardModRPCHandler = AddShardModRPCHandler,
    AddStategraphActionHandler = AddStategraphActionHandler,
    GetClientModRPC = GetClientModRPC,
    GetModRPC = GetModRPC,
    GetShardModRPC = GetShardModRPC,
    RegisterInventoryItemAtlas = RegisterInventoryItemAtlas,
    SendModRPCToClient = SendModRPCToClient,
    SendModRPCToServer = SendModRPCToServer,
    SendModRPCToShard = SendModRPCToShard,
}, workshop_groups)
Crafting.SetLedgerSink(function(item)
    local ledger = G.TheWorld.components.rf_forge_ledger
    if ledger ~= nil then
        ledger:Record(item, false)
    end
end)
WorkshopEquipment.InstallExpansion(workshop_equipment, AddComponentPostInit)
AddPrefabPostInit("bernie_big", function(inst)
    if G.TheWorld.ismastersim then
        LighterBernie.InstallBernie(inst)
    end
end)
AddPrefabPostInit("abigail", function(inst)
    if G.TheWorld.ismastersim then
        Wreath.InstallAbigail(inst)
    end
end)
for _, prefab in G.ipairs({ "ghostlyelixir_attack_buff", "ghostlyelixir_speed_buff" }) do
    AddPrefabPostInit(prefab, function(inst)
        if G.TheWorld.ismastersim then
            Wreath.InstallElixir(inst)
        end
    end)
end
for prefab in G.pairs(Rules.supported) do
    AddPrefabPostInit(prefab, function(inst)
        Cosmetics.InstallItem(inst)
        if G.TheWorld.ismastersim then
            inst:AddComponent("rf_identity")
            inst:AddComponent("rf_history")
            if inst.prefab == "lighter" then
                LighterFuel.InstallItem(inst)
                Lighter.InstallItem(inst)
                InstallLighterAura(inst)
            end
            BossHistory.InstallWeapon(inst)
            if workshop_equipment[inst.prefab] then
                WorkshopEquipment.Install(inst)
            else
                Reforge.Install(inst)
            end
            local repair = inst.components.forgerepairable
            if repair then
                local original = repair.onrepaired
                repair:SetOnRepaired(function(...)
                    local function refreshed(...)
                        BossHistory.InstallWeapon(inst)
                        return ...
                    end
                    if original then
                        return refreshed(original(...))
                    end
                    return refreshed()
                end)
            end
            Upgrade.OnSpawn(inst)
            Upgrade.Install(inst)
            if Terminal.HasRecipe(inst.prefab) then
                Terminal.Prepare(inst)
            end
        end
    end)
end

AddPlayerPostInit(function(player)
    if not G.TheWorld.ismastersim then
        return
    end
    ShieldBloodOverlay.InstallPlayer(player)
    player:AddComponent("rf_meteor_survey_receipt")
    Cosmetics.InstallPlayer(player)
    MeteorRefine.InstallPlayer(player)
    Wreath.InstallPlayer(player)
    if player.prefab == "willow" then
        Lighter.InstallPlayer(player)
        LighterBernie.InstallPlayer(player)
    end
    if player.prefab == "wanda" then
        player:AddComponent("rf_borrowed_time")
    end
    if player.components.health ~= nil and player.components.inventory ~= nil then
        player:AddComponent("rf_vitality")
        EndgameSets.Install(player)
    end
    player:ListenForEvent("builditem", function(_, data)
        local item = data and data.item
        if item == nil then
            return
        end
        Crafting.Assign(player, item, data.recipe)
    end)
end)

AddComponentPostInit("healer", MeteorRefine.InstallHealer)
AddComponentPostInit("combat", MeteorRefine.InstallCombat)

-- Preserve the native DoBuild chain when wrapping third-party builders.
AddComponentPostInit("builder", function(component)
    if G.TheWorld ~= nil and G.TheWorld.ismastersim then
        Crafting.InstallBuilder(component, G.require("components/builder").DoBuild)
        Terminal.Install(component, Crafting.CompleteTerminal)
    end
end)

if not G.TheNet:IsDedicated() then
    DisplayState.Reset()
    if type(AddGamePostInit) == "function" then
        AddGamePostInit(function()
            DisplayState.Reset()
        end)
    end
    local NativeHover = G.require("randomforge/presentation/native_hover")
    local ControllerInfo = G.require("randomforge/presentation/controller_info")
    local OreNameWave = G.require("randomforge/presentation/ore_name_wave")
    local LedgerClient = G.require("randomforge/presentation/ledger_client")
    Assets[#Assets + 1] = Asset("ATLAS", LedgerBook.atlas)
    Assets[#Assets + 1] = Asset("IMAGE", "images/rf_forge_ledger_ui.tex")
    Assets[#Assets + 1] = Asset("ANIM", "anim/cookbook_newrecipe.zip")
    AddClassPostConstruct("widgets/controls", G.require("randomforge/presentation/borrowed_time_hud"))
    AddClassPostConstruct("widgets/controls", ControllerInfo.InstallControls)
    AddClassPostConstruct("widgets/bloodover", ShieldBloodOverlay.InstallWidget)
    AddClassPostConstruct("widgets/inventorybar", ControllerInfo.InstallInventory)
    AddClassPostConstruct("components/builder_replica", Terminal.InstallReplica)
    AddClassPostConstruct("widgets/redux/craftingmenu_ingredients", Terminal.InstallIngredientWidget)
    AddClassPostConstruct("widgets/itemtile", G.require("randomforge/presentation/item_tile"))
    AddClassPostConstruct("widgets/itemtile", function(tile)
        NativeHover.InstallTile(tile)
        LedgerClient.InstallTile(tile)
    end)
    AddClassPostConstruct("widgets/hoverer", function(hoverer)
        -- The overlay reads the tooltip after NativeHover adds the detail lines.
        NativeHover.InstallHoverer(hoverer)
        OreNameWave.Install(hoverer)
    end)
end
