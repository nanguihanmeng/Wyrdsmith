local M = {}

local function state_for(player)
    local state = player._rf_dragonfly_aggro
    if state == nil then
        state = { pursuers = {}, quiet_since = GetTime(), last_hit = -math.huge }
        player._rf_dragonfly_aggro = state
    end
    return state
end

local function drop(player, source)
    local state = player ~= nil and player._rf_dragonfly_aggro or nil
    if state ~= nil and state.pursuers[source] ~= nil then
        state.pursuers[source] = nil
        state.quiet_since = GetTime()
    end
end

local function targets_player(source, combat, player)
    local health = source.components.health
    return source:IsValid()
        and not source:IsInLimbo()
        and (health == nil or not health:IsDead())
        and source.components.combat == combat
        and combat.target == player
        and not combat:IsAlly(player)
end

function M.InstallCombat(combat)
    if TheWorld == nil or not TheWorld.ismastersim then
        return
    end
    local source = combat.inst
    local tracked_player
    local function clear()
        drop(tracked_player, source)
        tracked_player = nil
    end
    local function refresh()
        local target = combat.target
        if tracked_player ~= target then
            clear()
        end
        if
            target ~= nil
            and target:HasTag("player")
            and not source:HasTag("player")
            and targets_player(source, combat, target)
        then
            state_for(target).pursuers[source] = combat
            tracked_player = target
        end
    end
    local events = {
        newcombattarget = refresh,
        droppedtarget = clear,
        death = clear,
        enterlimbo = clear,
        exitlimbo = refresh,
        onremove = clear,
    }
    for event, fn in pairs(events) do
        source:ListenForEvent(event, fn)
    end

    local remove = combat.OnRemoveFromEntity
    combat.OnRemoveFromEntity = function(self, ...)
        clear()
        for event, fn in pairs(events) do
            source:RemoveEventCallback(event, fn)
        end
        return remove(self, ...)
    end
    refresh()
end

function M.InstallPlayer(player)
    local state = state_for(player)
    player:ListenForEvent("onhitother", function(_, data)
        if data ~= nil and data.from_doattack and not data.redirected and (data.damageresolved or 0) > 0 then
            state.last_hit = GetTime()
        end
    end)
end

function M.IsQuiet(player, now, window)
    local state = state_for(player)
    for source, combat in pairs(state.pursuers) do
        if not targets_player(source, combat, player) then
            drop(player, source)
        end
    end
    return next(state.pursuers) == nil and now - math.max(state.quiet_since, state.last_hit) >= window
end

return M
