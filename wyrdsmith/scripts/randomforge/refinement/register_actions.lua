-- Register the alchemy-engine reforge and shadow-manipulator refinement actions.
local Language = require("randomforge/language")
return function(G, Reforge, MeteorRefine, api)
    local AddAction = api.AddAction
    local RegisterInventoryItemAtlas = api.RegisterInventoryItemAtlas
    local AddPrefabPostInit = api.AddPrefabPostInit
    local AddComponentAction = api.AddComponentAction
    local AddStategraphActionHandler = api.AddStategraphActionHandler
    local AddModRPCHandler = api.AddModRPCHandler
    local AddClientModRPCHandler = api.AddClientModRPCHandler
    local SendModRPCToClient = api.SendModRPCToClient
    local SendModRPCToServer = api.SendModRPCToServer
    local GetClientModRPC = api.GetClientModRPC
    local GetModRPC = api.GetModRPC
    if type(AddAction) == "function" then
        G.STRINGS.NAMES.RF_FORGE_REMNANT = Language.Text("余铸玉佩", "Jade Forge Remnant")
        for tier = 1, 3 do
            RegisterInventoryItemAtlas(
                "images/inventoryimages/rf_forge_remnant.xml",
                "rf_forge_remnant_" .. tier .. ".tex"
            )
        end
        AddPrefabPostInit("world", function(world)
            if world.ismastersim then
                world:AddComponent("rf_reforge_recovery")
            end
        end)
        AddPrefabPostInit("researchlab2", function(inst)
            inst:AddTag(Reforge.station_tag)
        end)
        local reforge_action = AddAction("RF_REFORGE", Language.Text("复铸", "Reforge"), Reforge.Restore)
        reforge_action.distance = G.TUNING.RESEARCH_MACHINE_DIST
        local function is_remnant(inst)
            return inst._rf_remnant_source ~= nil and inst._rf_remnant_source:value() ~= ""
        end
        AddComponentAction("INVENTORY", "inventoryitem", function(inst, doer, actions, right)
            -- The native mouse inventory right-click collects with right == nil.
            if
                is_remnant(inst)
                and (right or right == nil and doer.replica.inventory:GetActiveItem() == nil)
                and Reforge.FindStation(doer) ~= nil
            then
                actions[#actions + 1] = reforge_action
            end
        end)
        AddComponentAction("USEITEM", "inventoryitem", function(inst, doer, target, actions, right)
            if not right and is_remnant(inst) and Reforge.CanUseStation(doer, target) then
                actions[#actions + 1] = reforge_action
            end
        end)
        AddStategraphActionHandler("wilson", G.ActionHandler(reforge_action, "doshortaction"))
        AddStategraphActionHandler("wilson_client", G.ActionHandler(reforge_action, "doshortaction"))
    end
    if
        type(AddAction) == "function"
        and type(AddModRPCHandler) == "function"
        and type(AddClientModRPCHandler) == "function"
    then
        local ns = "wyrdsmith_meteor_refine"
        local next_request_id = 0
        local function show_result(id, ok)
            local screen = G.TheFrontEnd ~= nil and G.TheFrontEnd:GetActiveScreen() or nil
            if screen ~= nil and screen.name == "RFMeteorRefine" then
                screen:Result(id, ok)
            end
        end
        local function entity(value)
            return type(value) == "table" and G.Ents[value.GUID] == value
        end
        local function reply(player, id, ok)
            if not G.TheNet:IsDedicated() and player == G.ThePlayer then
                show_result(id, ok)
            elseif player.userid ~= nil then
                SendModRPCToClient(GetClientModRPC(ns, "result"), player.userid, id, ok)
            end
        end
        local function perform(player, id, operation)
            if type(id) ~= "number" or id < 1 or id >= 2 ^ 31 or id ~= math.floor(id) then
                return
            end
            local last = player._rf_refinement_request
            if last ~= nil and id <= last.id then
                if id == last.id and last.success ~= nil then
                    reply(player, id, last.success)
                end
                return
            end
            local request = { id = id }
            player._rf_refinement_request = request
            local ok, success = pcall(operation)
            if not ok then
                print("[RandomForge] refinement request: " .. tostring(success))
            end
            request.success = ok and success == true
            reply(player, id, request.success)
        end
        local function commit(player, station, item, ore, expected, slot, id)
            perform(player, id, function()
                return entity(station)
                    and entity(item)
                    and entity(ore)
                    and MeteorRefine.Hammer(player, station, item, ore, expected, slot)
            end)
        end
        local function craft(player, station, slot, id)
            perform(player, id, function()
                return entity(station) and MeteorRefine.CraftCrystal(player, station, slot)
            end)
        end
        local function begin_request(screen)
            next_request_id = next_request_id + 1
            screen:WaitFor(next_request_id)
            return next_request_id
        end
        local function open(station)
            if G.ThePlayer == nil or station == nil or not station:IsValid() or G.TheFrontEnd == nil then
                return
            end
            local current = G.TheFrontEnd:GetActiveScreen()
            if current ~= nil and current.name == "RFMeteorRefine" then
                return
            end
            local screen = G.require("screens/rf_meteor_refine")
            G.TheFrontEnd:PushScreen(screen(G.ThePlayer, station, function(window, target, item, ore, expected, slot)
                local id = begin_request(window)
                if G.TheWorld.ismastersim then
                    commit(G.ThePlayer, target, item, ore, expected, slot, id)
                else
                    SendModRPCToServer(GetModRPC(ns, "hammer"), target, item, ore, expected, slot, id)
                end
            end, function(window, target, slot)
                local id = begin_request(window)
                if G.TheWorld.ismastersim then
                    craft(G.ThePlayer, target, slot, id)
                else
                    SendModRPCToServer(GetModRPC(ns, "craft"), target, slot, id)
                end
            end))
        end
        AddClientModRPCHandler(ns, "open", open)
        AddClientModRPCHandler(ns, "result", show_result)
        AddModRPCHandler(ns, "hammer", commit)
        AddModRPCHandler(ns, "craft", craft)
        local action = AddAction("RF_METEOR_REFINE", "陨石精炼", function(act)
            local player, station = act.doer, act.target
            if not MeteorRefine.CanOpen(player, station) then
                return false
            end
            if not G.TheNet:IsDedicated() and player == G.ThePlayer then
                open(station)
            elseif player.userid ~= nil then
                SendModRPCToClient(GetClientModRPC(ns, "open"), player.userid, station)
            end
            return true
        end)
        action.rmb = true
        action.distance = 3
        AddComponentAction("SCENE", "prototyper", function(inst, _, actions, right)
            if right and inst.prefab == "researchlab3" then
                actions[#actions + 1] = action
            end
        end)
        AddStategraphActionHandler("wilson", G.ActionHandler(action, "doshortaction"))
        AddStategraphActionHandler("wilson_client", G.ActionHandler(action, "doshortaction"))
    end
end
