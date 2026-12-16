local Survey = require("randomforge/meteors/survey")
local Language = require("randomforge/language")
local json = require("json")

local NS = "wyrdsmith_meteor_survey"

return function(api)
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
        Survey.Query(player, dial, eye, id, function(status, data)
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
        if ThePlayer == nil or TheFrontEnd == nil or not Survey.CanUse(ThePlayer, dial) then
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
        local data = Survey.Snapshot(TheWorld)
        api.SendModRPCToShard(
            api.GetShardModRPC(NS, "result"),
            tostring(source),
            ticket,
            data ~= nil and json.encode(data) or ""
        )
    end)
    api.AddShardModRPCHandler(NS, "result", Survey.ReceiveShardResult)

    local open_action = api.AddAction("RF_METEOR_SURVEY", Language.Text("观测陨石", "Survey Meteors"), function(act)
        if not Survey.CanUse(act.doer, act.target) then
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
    open_action.distance = Survey.distance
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
