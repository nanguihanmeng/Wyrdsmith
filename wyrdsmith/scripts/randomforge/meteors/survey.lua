local Catalog = require("randomforge/meteors/catalog")
local Terrain = require("randomforge/meteors/terrain")
local Language = require("randomforge/language")
local json = require("json")

local M = {}
local NS = "wyrdsmith_meteor_survey"
local DISTANCE = 3
local TIMEOUT = 5
local eyes = {
    redmooneye = true,
    bluemooneye = true,
    purplemooneye = true,
    greenmooneye = true,
    orangemooneye = true,
    yellowmooneye = true,
}
local english_regions = {
    mosaic = "Mosaic",
    grass = "Grassland",
    savanna = "Savanna",
    forest = "Evergreen Forest",
    birch = "Deciduous Forest",
    rocky = "Rockyland",
    oasis = "Oasis Desert",
    dragonfly = "Dragonfly Desert",
    marsh = "Marsh",
    lunar = "Lunar Island",
}
local next_shard_ticket = 0
local pending = {}

function M.IsEye(item)
    return item ~= nil and eyes[item.prefab] == true
end

function M.CanUse(player, dial)
    return player ~= nil
        and player:IsValid()
        and player:HasTag("player")
        and not player:HasTag("playerghost")
        and dial ~= nil
        and dial:IsValid()
        and dial.prefab == "moondial"
        and not dial:IsInLimbo()
        and player:IsNear(dial, DISTANCE)
end

local function owned_eye(player, item)
    local inventory = player.components.inventory
    if inventory == nil or not M.IsEye(item) or not item:IsValid() then
        return false
    end
    local held = item.components.inventoryitem
    local overflow = inventory:GetOverflowContainer()
    return held ~= nil
        and (
            held.owner == player
            or (overflow ~= nil and not overflow.readonlycontainer and overflow.inst == held.owner)
        )
end

function M.Snapshot(world)
    local scheduler = world.components.rf_meteor_scheduler
    if scheduler == nil or not scheduler.ready then
        return nil
    end
    local sea = world:HasTag("shipwrecked")
    local rows = {}
    for rock in pairs(scheduler.active) do
        if scheduler:IsActive(rock) then
            local x, _, z = rock.Transform:GetWorldPosition()
            local family, region = Terrain.ClassifyAtPoint(world.Map, x, z, sea)
            rows[#rows + 1] = { x = x, z = z, family = family, region = region, day = rock.rf_meteor_landing_day }
        end
    end
    table.sort(rows, function(a, b)
        if (a.day or 0) ~= (b.day or 0) then
            return (a.day or 0) > (b.day or 0)
        end
        return a.x < b.x or a.x == b.x and a.z < b.z
    end)
    return { shard = tostring(TheShard:GetShardId()), sea = sea, rows = rows }
end

function M.LocationName(data, row)
    local world = data.sea and Language.Text("海难", "Shipwrecked") or Language.Text("地表", "Surface")
    local family = Catalog.Families[row.family]
    local region = Terrain.RegionName(row.family, row.region) or (family ~= nil and family[1])
    if Language.IsEnglish() and family ~= nil then
        region = english_regions[row.family]
    end
    region = region or Language.Text("地形未知", "Unknown terrain")
    local day = row.day ~= nil and string.format(Language.Text("第 %d 天", "Day %d"), row.day)
        or Language.Text("较早坠落", "Earlier fall")
    return string.format("%s · %s · %s", day, world, region)
end

local function pay(player, dial, eye, data, send)
    local receipt = player.components.rf_meteor_survey_receipt
    if data == nil or receipt == nil then
        send("unavailable")
        return
    end
    if not M.CanUse(player, dial) or not owned_eye(player, eye) then
        send("invalid")
        return
    end
    local inventory = player.components.inventory
    local unit = inventory:RemoveItem(eye, false, true)
    if unit == nil or not unit:IsValid() or unit.components.inventoryitem:IsHeld() then
        send("invalid")
        return
    end
    if not M.CanUse(player, dial) or not M.IsEye(unit) then
        inventory:GiveItem(unit)
        send("invalid")
        return
    end
    receipt:Record(data)
    unit:Remove()
    send("ok", receipt:Read())
end

function M.Query(player, dial, eye, id, send, ask_shard)
    if not TheWorld.ismastersim or type(id) ~= "number" or id < 1 or id ~= math.floor(id) or id >= 2 ^ 31 then
        return
    end
    local previous = player._rf_meteor_survey
    if previous ~= nil and id <= previous.id then
        if id == previous.id and previous.status ~= nil then
            send(previous.status, previous.data)
        end
        return
    end
    local transaction = { id = id }
    player._rf_meteor_survey = transaction
    local function finish(status, data)
        -- Keep the receipt even after the submitted Moonlens entity has been removed.
        transaction.status, transaction.data = status, data
        send(status, data)
    end
    if not M.CanUse(player, dial) or not owned_eye(player, eye) then
        finish("invalid")
        return
    end
    if TheWorld.components.rf_meteor_scheduler ~= nil then
        pay(player, dial, eye, M.Snapshot(TheWorld), finish)
        return
    end
    local master = tostring(SHARDID.MASTER)
    if not Shard_IsWorldAvailable(master) or tostring(TheShard:GetShardId()) == master then
        finish("unavailable")
        return
    end
    next_shard_ticket = next_shard_ticket + 1
    local ticket = next_shard_ticket
    local function complete(data)
        if player:IsValid() and player._rf_meteor_survey == transaction then
            pay(player, dial, eye, data, finish)
        end
    end
    local timeout = TheWorld:DoTaskInTime(TIMEOUT, function()
        pending[ticket] = nil
        complete(nil)
    end)
    pending[ticket] = { master = master, timeout = timeout, complete = complete }
    ask_shard(master, ticket)
end

function M.Install(api)
    local next_request_id = 0
    local request
    local function current_request()
        if request ~= nil and (request.world ~= TheWorld or request.player ~= ThePlayer) then
            request = nil
        end
        return request
    end
    local function receive_result(id, status, data)
        local current = current_request()
        if current == nil or id ~= current.id then
            return
        end
        request = nil
        if status == "ok" then
            require("randomforge/presentation/meteor_survey_map").Store(data)
        end
        local screen = current.screen
        if screen ~= nil and screen.inst:IsValid() then
            screen:Result(id, status, data)
        end
    end
    local function serve(player, dial, eye, id)
        dial = type(dial) == "table" and Ents[dial.GUID] == dial and dial or nil
        eye = type(eye) == "table" and Ents[eye.GUID] == eye and eye or nil
        M.Query(player, dial, eye, id, function(status, data)
            if not TheNet:IsDedicated() and player == ThePlayer then
                receive_result(id, status, data)
            elseif player.userid ~= nil and player.userid ~= "" then
                api.SendModRPCToClient(
                    api.GetClientModRPC(NS, "result"),
                    player.userid,
                    id,
                    status,
                    data ~= nil and json.encode(data) or ""
                )
            end
        end, function(master, ticket)
            api.SendModRPCToShard(api.GetShardModRPC(NS, "query"), master, ticket)
        end)
    end
    local function open(dial, data)
        if ThePlayer == nil or TheFrontEnd == nil or not M.CanUse(ThePlayer, dial) then
            return
        end
        local current = TheFrontEnd:GetActiveScreen()
        if current ~= nil and current.name == "RFMeteorSurvey" then
            return
        end
        if data ~= nil then
            require("randomforge/presentation/meteor_survey_map").Store(data)
        end
        local Screen = require("screens/rf_meteor_survey")
        local screen = Screen(ThePlayer, function(window, eye)
            local current = current_request()
            if current == nil then
                if eye == nil then
                    return
                end
                next_request_id = next_request_id + 1
                current = { id = next_request_id, player = ThePlayer, world = TheWorld, dial = dial, eye = eye }
                request = current
            end
            current.screen = window
            window:WaitFor(current.id)
            local station = current.dial:IsValid() and current.dial or nil
            local lens = current.eye:IsValid() and current.eye or nil
            if TheWorld.ismastersim then
                serve(ThePlayer, station, lens, current.id)
            else
                api.SendModRPCToServer(api.GetModRPC(NS, "survey"), station, lens, current.id)
            end
        end)
        local pending_request = current_request()
        if pending_request ~= nil then
            pending_request.screen = screen
            screen:WaitFor(pending_request.id, true)
        end
        TheFrontEnd:PushScreen(screen)
    end
    api.AddClientModRPCHandler(NS, "open", function(dial, payload)
        open(dial, payload ~= nil and payload ~= "" and json.decode(payload) or nil)
    end)
    api.AddClientModRPCHandler(NS, "result", function(id, status, payload)
        local data = payload ~= "" and json.decode(payload) or nil
        receive_result(id, status, data)
    end)
    api.AddModRPCHandler(NS, "survey", serve)
    api.AddShardModRPCHandler(NS, "query", function(source, ticket)
        local data = M.Snapshot(TheWorld)
        api.SendModRPCToShard(
            api.GetShardModRPC(NS, "result"),
            tostring(source),
            ticket,
            data ~= nil and json.encode(data) or ""
        )
    end)
    api.AddShardModRPCHandler(NS, "result", function(source, ticket, payload)
        local request = pending[ticket]
        if request == nil or request.master ~= tostring(source) then
            return
        end
        pending[ticket] = nil
        request.timeout:Cancel()
        request.complete(payload ~= "" and json.decode(payload) or nil)
    end)

    local open_action = api.AddAction("RF_METEOR_SURVEY", Language.Text("观测陨石", "Survey Meteors"), function(act)
        if not M.CanUse(act.doer, act.target) then
            return false
        end
        local receipt = act.doer.components.rf_meteor_survey_receipt
        local last_result = receipt ~= nil and receipt:Read() or nil
        if not TheNet:IsDedicated() and act.doer == ThePlayer then
            open(act.target, last_result)
        elseif act.doer.userid ~= nil and act.doer.userid ~= "" then
            api.SendModRPCToClient(
                api.GetClientModRPC(NS, "open"),
                act.doer.userid,
                act.target,
                last_result ~= nil and json.encode(last_result) or ""
            )
        end
        return true
    end)
    open_action.distance = DISTANCE
    -- Moon Dial mutation also collects on left-click. Keep it available on right-click.
    open_action.priority = ACTIONS.MUTATE.priority + 1
    api.AddComponentAction("SCENE", "workable", function(inst, doer, actions, right)
        if not right and inst.prefab == "moondial" and not doer:HasTag("playerghost") then
            actions[#actions + 1] = open_action
        end
    end)
    api.AddStategraphActionHandler("wilson", ActionHandler(open_action, "doshortaction"))
    api.AddStategraphActionHandler("wilson_client", ActionHandler(open_action, "doshortaction"))
end

return M
