local M = {}
local FLASH_EVENT = "rf_voidcloth_shield_attack_flash"

function M.InstallClassified(classified)
    classified.rf_voidcloth_shield_attack_flash = net_event(classified.GUID, FLASH_EVENT)
    if not TheWorld.ismastersim then
        classified:ListenForEvent(FLASH_EVENT, function()
            local owner = classified.entity:GetParent()
            if owner ~= nil and owner == ThePlayer then
                owner:PushEvent(FLASH_EVENT)
            end
        end)
    end
end

function M.InstallPlayer(player)
    player:ListenForEvent("attacked", function(_, data)
        local state = player._rf_endgame_sets
        if (data ~= nil and data.redirected) or (state ~= nil and state.shield_blocked_hit) then
            return
        end
        if player.player_classified ~= nil then
            player.player_classified.rf_voidcloth_shield_attack_flash:push()
        end
        player:PushEvent(FLASH_EVENT)
    end)
end

function M.InstallWidget(widget)
    local inst, owner = widget.inst, widget.owner
    local listening = inst.event_listening
    local attacked = listening ~= nil and listening.attacked
    local callbacks = attacked and attacked[owner]
    if not callbacks or #callbacks ~= 1 then
        return
    end
    -- Move only BloodOver's attack flash. Keep native combat notifications
    -- and the widget's separate environmental and periodic damage cues.
    inst:RemoveEventCallback("attacked", callbacks[1], owner)
    inst:ListenForEvent(FLASH_EVENT, function()
        widget:Flash()
    end, owner)
end

return M
