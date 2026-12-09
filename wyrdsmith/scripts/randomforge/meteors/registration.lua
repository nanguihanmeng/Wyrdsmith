local Rules = require("randomforge/meteors/rules")
local Catalog = require("randomforge/meteors/catalog")
local Terrain = require("randomforge/meteors/terrain")
local Meteor = {}
local NS = "wyrdsmith_meteor"
local RECOIL_REASON = "RF_METEOR_TOOL_TOO_WEAK"

local function EquippedTool(worker)
    local inventory = worker ~= nil and worker.components.inventory or nil
    return inventory ~= nil and inventory:GetEquippedItem(EQUIPSLOTS.HANDS) or nil
end

local function IsPickaxe(item)
    return item ~= nil
        and item:IsValid()
        and item.components.tool ~= nil
        and item.components.tool:CanDoAction(ACTIONS.MINE)
end

local function ShowPrompt()
    if not TheNet:IsDedicated() then
        Networking_SystemMessage("这块陨石需要更坚硬的镐子。")
    end
end

local function Deflect(api, rock, worker)
    rock.SoundEmitter:PlaySound("daywalker/pillar/pickaxe_hit_unbreakable")
    if worker.sg ~= nil and worker.sg.statemem.recoilstate ~= nil then
        worker:PushEventImmediate("recoil_off", { target = rock })
    end
    local now = GetTime()
    if
        worker.userid ~= nil
        and worker.userid ~= ""
        and (worker._rf_meteor_prompt_at == nil or now >= worker._rf_meteor_prompt_at)
    then
        worker._rf_meteor_prompt_at = now + 4
        if not TheNet:IsDedicated() and worker.userid == TheNet:GetUserID() then
            ShowPrompt()
        else
            api.SendModRPCToClient(api.GetClientModRPC(NS, "tool"), worker.userid)
        end
    end
end

local function InstallActions(api)
    local original_mine = ACTIONS.MINE.fn
    ACTIONS.MINE.fn = function(action)
        local rock = action.target
        if rock == nil or not rock:HasTag("rf_celestial_meteor") then
            return original_mine(action)
        end
        local worker, tool = action.doer, action.invobject
        local workable = rock.components.workable
        if
            worker == nil
            or not worker:HasTag("player")
            or workable == nil
            or not workable:CanBeWorked()
            or tool ~= EquippedTool(worker)
            or not IsPickaxe(tool)
        then
            return false
        end
        if not Rules.CanMineWith(tool.prefab) then
            Deflect(api, rock, worker)
            return false, RECOIL_REASON
        end
        rock.rf_meteor_worker = worker
        local success, reason = original_mine(action)
        rock.rf_meteor_worker = nil
        return success, reason
    end

    local original_look = ACTIONS.LOOKAT.fn
    ACTIONS.LOOKAT.fn = function(action)
        if
            action.target ~= nil
            and action.target:HasTag("rf_celestial_meteor")
            and IsPickaxe(EquippedTool(action.doer))
        then
            return false
        end
        return original_look(action)
    end

    local original_fail_string = GetActionFailString
    GetActionFailString = function(inst, action, reason)
        -- The targeted client prompt already explains this recoil.
        if action == ACTIONS.MINE.id and reason == RECOIL_REASON then
            return nil
        end
        return original_fail_string(inst, action, reason)
    end
end

local function ShowAnnouncement(family, region)
    local data = Catalog.Families[family]
    if data ~= nil and not TheNet:IsDedicated() then
        local name = Terrain.RegionName(family, region) or data[1]
        Networking_Announcement("一块珍贵的天外陨石坠落在「" .. name .. "」。")
    end
end

local function NotifyResidents(api, family, region)
    local rpc = api.GetClientModRPC(NS, "landed")
    local host = not TheNet:IsDedicated() and TheNet:GetUserID() or nil
    for _, player in ipairs(AllPlayers) do
        if player.userid ~= nil and player.userid ~= "" then
            if player.userid == host then
                ShowAnnouncement(family, region)
            else
                api.SendModRPCToClient(rpc, player.userid, family, region)
            end
        end
    end
end

function Meteor.Install(api)
    InstallActions(api)
    for family in pairs(Catalog.Families) do
        for tier = 1, 3 do
            api.RegisterInventoryItemAtlas(Catalog.Atlas, Catalog.OrePrefab(family, tier) .. ".tex")
        end
    end
    api.AddClientModRPCHandler(NS, "landed", ShowAnnouncement)
    api.AddClientModRPCHandler(NS, "tool", ShowPrompt)
    api.AddShardModRPCHandler(NS, "landed", function(_, day, family, region)
        local world = TheWorld
        if
            world == nil
            or not world.ismastersim
            or world.components.rf_meteor_scheduler ~= nil
            or Catalog.Families[family] == nil
            or type(day) ~= "number"
            or not Rules.IsScheduledDay(day)
            or day <= (world._rf_meteor_announcement_day or 0)
        then
            return
        end
        world._rf_meteor_announcement_day = day
        NotifyResidents(api, family, region)
    end)
    local function InstallScheduler(world)
        if not world.ismastersim or world.components.rf_meteor_scheduler ~= nil then
            return
        end
        world:AddComponent("rf_meteor_scheduler")
        world:ListenForEvent("rf_meteor_landed", function(_, data)
            NotifyResidents(api, data.family, data.region)
            local connected = Shard_GetConnectedShards()
            if connected ~= nil then
                local rpc = api.GetShardModRPC(NS, "landed")
                for shard in pairs(connected) do
                    if tostring(shard) ~= tostring(TheShard:GetShardId()) then
                        api.SendModRPCToShard(rpc, tostring(shard), data.day, data.family, data.region)
                    end
                end
            end
        end)
    end
    api.AddPrefabPostInit("forest", InstallScheduler)
    api.AddPrefabPostInit("shipwrecked", InstallScheduler)
end

return Meteor
