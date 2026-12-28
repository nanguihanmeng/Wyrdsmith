local Rules = require("randomforge/equipment/endgame_set_rules").void_hat
local Loadout = require("randomforge/equipment/endgame_set_loadout")
local M = {}
local KEY = "rf_voidclothhat_return"

function M.ClearPending(state, player)
    state.pending, state.interruption_until = nil, nil
    if state.expires ~= nil then
        state.expires = nil
        local locomotor = player.components.locomotor
        if locomotor ~= nil then
            locomotor:RemoveExternalSpeedMultiplier(player, KEY)
        end
    end
end

function M.Update(state, player, quality, now)
    local locomotor = player.components.locomotor
    if locomotor == nil then
        return
    end
    if quality <= 2 then
        M.ClearPending(state, player)
        return
    end
    if state.pending and now >= state.pending then
        state.pending = nil
    end
    if
        state.pending
        and (player.sg == nil or not (player.sg:HasStateTag("knockback") or player.sg:HasStateTag("busy")))
    then
        state.pending, state.expires, state.ready = nil, now + 2, now + 8
        locomotor:SetExternalSpeedMultiplier(player, KEY, 1 + Rules[quality])
    end
    if state.expires ~= nil and now >= state.expires then
        state.expires = nil
        locomotor:RemoveExternalSpeedMultiplier(player, KEY)
    end
end

function M.OnDamage(state, quality, now)
    if quality > 2 and state.pending == nil and now >= (state.ready or 0) then
        state.pending = now + 6
    end
end

function M.Listen(player, state, is_enemy)
    local function observe(attacker)
        if is_enemy(player, attacker) and GetTime() >= (state.ready or 0) then
            local gear = Loadout.Read(player.components.inventory)
            if gear.void_head > 2 then
                -- The stategraph receives the same attack event after listeners.
                state.interruption_until = GetTime() + 3 * FRAMES
            end
        end
    end
    player:ListenForEvent("attacked", function(_, data)
        if data ~= nil and not data.redirected then
            observe(data.attacker)
        end
    end)
    player:ListenForEvent("knockback", function(_, data)
        if data ~= nil then
            observe(data.knocker)
        end
    end)
    player:ListenForEvent("newstate", function(_, data)
        local now = GetTime()
        if state.interruption_until == nil or now > state.interruption_until or data == nil then
            return
        end
        local name = data.statename
        if
            (player.sg ~= nil and player.sg:HasStateTag("knockback"))
            or (type(name) == "string" and string.sub(name, 1, 3) == "hit")
            or name == "repelled"
            or name == "electrocute"
        then
            state.interruption_until = nil
            M.OnDamage(state, Loadout.Read(player.components.inventory).void_head, now)
        end
    end)
end

return M
