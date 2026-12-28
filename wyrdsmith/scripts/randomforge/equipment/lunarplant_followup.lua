local Rules = require("randomforge/equipment/endgame_set_rules").followup
local Damage = require("randomforge/equipment/endgame_followup_damage")
local History = require("randomforge/history/boss_history")
local M = {}

function M.Refresh(state, quality, now)
    if state.quality ~= quality then
        state.quality, state.hits = quality, 0
        state.hit_ready, state.time_ready = nil, nil
        state.next_time = quality > 2 and now + Rules[quality].seconds or nil
    end
    if state.next_time ~= nil and now >= state.next_time then
        state.time_ready, state.next_time = state.next_time, nil
    end
end

function M.OnHit(state, player, target, weapon, now)
    local rule = Rules[state.quality]
    if rule == nil or rule.hits == nil then
        return
    end
    if state.hit_ready == nil then
        state.hits = state.hits + 1
        if state.hits >= rule.hits then
            state.hit_ready, state.hits = now, 0
        end
    end
    local health = target:IsValid() and target.components.health
    local combat = health and target.components.combat
    if
        not combat
        or type(combat.GetAttacked_Internal) ~= "function"
        or health:IsDead()
        or not combat:CanBeAttacked(player)
    then
        return
    end
    local from_hits = state.hit_ready ~= nil and (state.time_ready == nil or state.hit_ready <= state.time_ready)
    if not from_hits and state.time_ready == nil then
        return
    end
    local ordinary, planar, allocation = Damage.Choose(target, player, weapon, rule.damage)
    local before = health.currenthealth
    History.WithSource(
        weapon,
        combat.GetAttacked_Internal,
        combat,
        player,
        ordinary,
        weapon,
        nil,
        { planar = planar },
        false
    )
    local dealt = before - health.currenthealth
    if dealt <= 0 then
        return
    end
    local source
    if from_hits then
        state.hit_ready = nil
        source = "hits"
    else
        state.time_ready, state.next_time = nil, now + rule.seconds
        source = "timer"
    end
    local sanity = player.components.sanity
    if sanity ~= nil and not sanity:IsLunacyMode() and not player.components.health:IsDead() then
        sanity:DoDelta(rule.sanity)
    end
    player:PushEvent(
        "rf_lunarplant_followup",
        { target = target, source = source, allocation = allocation, damage = dealt }
    )
end

return M
