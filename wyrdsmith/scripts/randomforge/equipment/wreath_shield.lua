local Rules = require("randomforge/equipment/wreath_rules")
local M = {}

local function monster(attacker)
    return attacker ~= nil
        and attacker:IsValid()
        and not attacker:HasTag("player")
        and (attacker:HasTag("monster") or attacker:HasTag("epic"))
end

function M.Install(item)
    local armor = item.components.armor
    local owner, fx, duration, cooldown, old_on_damage, sanity_wear
    local function on_armor_damaged()
        if fx ~= nil and fx:IsValid() then
            fx.AnimState:PlayAnimation("hit")
            fx.AnimState:PushAnimation("idle_loop", true)
        end
    end
    local function stop()
        if duration == nil then
            return
        end
        duration:Cancel()
        duration = nil
        cooldown = GetTime() + TUNING.ARMOR_RUINSHAT_COOLDOWN
        armor:SetAbsorption(Rules.absorption)
        armor.ontakedamage = old_on_damage
        item:RemoveTag("forcefield")
        if fx ~= nil and fx:IsValid() then
            fx:kill_fx()
        end
        fx = nil
        item:RemoveEventCallback("armordamaged", on_armor_damaged)
    end
    local function try_proc(_, data)
        if
            duration ~= nil
            or (cooldown ~= nil and GetTime() < cooldown)
            or not ShouldProcOnAttackedOrBlocked(item, owner, data)
            or not TryLuckRoll(owner, TUNING.ARMOR_RUINSHAT_PROC_CHANCE, LuckFormulas.RuinsHatProc)
        then
            return
        end
        item:AddTag("forcefield")
        fx = SpawnPrefab("rf_wreath_forcefieldfx")
        if fx ~= nil then
            fx.entity:SetParent(owner.entity)
            fx.Transform:SetPosition(0, 0.2, 0)
        end
        item:ListenForEvent("armordamaged", on_armor_damaged)
        armor:SetAbsorption(TUNING.FULL_ABSORPTION)
        old_on_damage = armor.ontakedamage
        local wearer = owner
        armor.ontakedamage = function(_, amount)
            if wearer.components.sanity ~= nil then
                wearer.components.sanity:DoDelta(-(sanity_wear or amount) * TUNING.ARMOR_RUINSHAT_DMG_AS_SANITY, false)
            end
        end
        duration = item:DoTaskInTime(TUNING.ARMOR_RUINSHAT_DURATION, stop)
    end
    local function detach()
        stop()
        if owner ~= nil then
            item:RemoveEventCallback("attacked", try_proc, owner)
            item:RemoveEventCallback("onremove", detach, owner)
            owner = nil
        end
    end
    local function refresh()
        local equipped = item.components.equippable:IsEquipped()
        local wearer = equipped and item.components.inventoryitem.owner or nil
        if wearer == owner then
            return
        end
        detach()
        if wearer ~= nil then
            owner = wearer
            item:ListenForEvent("attacked", try_proc, owner)
            item:ListenForEvent("onremove", detach, owner)
        end
    end
    item:ListenForEvent("equipped", refresh)
    item:ListenForEvent("unequipped", detach)
    item:ListenForEvent("onremove", detach)
    refresh()
    return {
        wear_multiplier = function(attacker)
            return duration ~= nil and monster(attacker) and Rules.shield_wear or nil
        end,
        take_damage = function(original_wear, take_damage, ...)
            if duration == nil then
                return take_damage(...)
            end
            -- Charge sanity on native wear before the flower crown's reductions.
            -- A nested noncombat loss uses its own native amount.
            local previous = sanity_wear
            sanity_wear = original_wear
            local result = { pcall(take_damage, ...) }
            sanity_wear = previous
            if not result[1] then
                error(result[2], 0)
            end
            return unpack(result, 2)
        end,
        refresh = refresh,
        remove = function()
            detach()
            item:RemoveEventCallback("equipped", refresh)
            item:RemoveEventCallback("unequipped", detach)
            item:RemoveEventCallback("onremove", detach)
        end,
    }
end

return M
