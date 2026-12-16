local Config = require("randomforge/equipment/lighter_rules")
local BossHistory = require("randomforge/history/boss_history")

local M = {}
local excluded = { "player", "companion", "wall", "structure" }

local function alive(inst)
    return inst ~= nil and inst:IsValid() and inst.components.health ~= nil and not inst.components.health:IsDead()
end

function M.CanMark(player, target)
    return alive(target)
        and not target:IsInLimbo()
        and not target:HasAnyTag(unpack(excluded))
        and target.components.combat ~= nil
        and player.components.combat:CanTarget(target)
        and not player.components.combat:IsAlly(target)
end

function M.GetMark(target, attacker, item)
    local by_attacker = target ~= nil and target._rf_lighter_burn
    local by_item = by_attacker and by_attacker[attacker]
    local burn = by_item and by_item[item]
    return burn and burn.expires >= GetTime() and burn or nil
end

function M.Clear(item)
    if item._rf_lighter_active_burns ~= nil then
        for _, stop in pairs(item._rf_lighter_active_burns) do
            stop()
        end
    end
end

function M.Apply(player, target, item, data, affinity)
    if not M.CanMark(player, target) then
        return false
    end
    local profile = Config.modes[affinity]
    local now = GetTime()
    local marks = target._rf_lighter_burn or {}
    target._rf_lighter_burn = marks
    local weapons = marks[player] or {}
    marks[player] = weapons
    local burn = weapons[item]
    if burn == nil then
        burn = { stacks = 0 }
        weapons[item] = burn
        local active = item._rf_lighter_active_burns or {}
        item._rf_lighter_active_burns = active
        local function stop()
            if burn.task ~= nil then
                burn.task:Cancel()
                burn.task = nil
            end
            weapons[item] = nil
            if next(weapons) == nil then
                marks[player] = nil
            end
            active[burn] = nil
            target:RemoveEventCallback("onremove", stop)
        end
        burn.task = target:DoPeriodicTask(1, function()
            local health = target.components.health
            if
                not alive(player)
                or health == nil
                or health:IsDead()
                or target:IsInLimbo()
                or GetTime() > burn.expires
            then
                stop()
                return
            end
            local damage = burn.per_stack * burn.stacks * health:GetFireDamageScale()
            if damage > 0 then
                -- Direct health loss uses fire resistance without igniting the target.
                BossHistory.WithHealthSource(
                    target,
                    player,
                    item,
                    health.DoDelta,
                    health,
                    -damage,
                    true,
                    "rf_lighter_burn",
                    nil,
                    player
                )
            end
        end)
        active[burn] = stop
        target:ListenForEvent("onremove", stop)
    elseif burn.expires < now then
        burn.stacks = 0
    end
    local previous_stacks = burn.stacks
    burn.stacks = math.min(Config.max_stacks, previous_stacks + profile.stacks)
    burn.expires = now + profile.duration
    burn.per_stack = profile.burn[data.quality] / Config.max_stacks
    return previous_stacks < Config.max_stacks and burn.stacks == Config.max_stacks
end

return M
