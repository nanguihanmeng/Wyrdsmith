local M = {}

function M.Record(item)
    local identity = item.components.rf_identity
    return identity ~= nil and not identity:IsQuarantined() and identity.record or nil
end

function M.IsEmpty(item)
    return item:HasTag("fueldepleted")
end

function M.GetWearer(item)
    local c = item.components
    return c.equippable:IsEquipped() and c.inventoryitem.owner or nil
end

function M.InvalidateShots(item)
    item._rf_lighter_shot_epoch = (item._rf_lighter_shot_epoch or 0) + 1
end

function M.CaptureShot(item, owner)
    return { owner = owner, item = item, epoch = item._rf_lighter_shot_epoch }
end

function M.CanLandShot(shot)
    if shot == nil or shot.owner == nil then
        return false
    end
    local item, owner = shot.item, shot.owner
    -- Native projectile impact resolves the current inventory owner. The epoch
    -- also rejects a shot if the item was returned or refilled before impact.
    return item:IsValid()
        and owner:IsValid()
        and not owner.components.health:IsDead()
        and item.components.inventoryitem.owner == owner
        and item._rf_lighter_shot_epoch == shot.epoch
        and not item.components.fueled:IsEmpty()
end

function M.Mode(player)
    if player == nil or player.prefab ~= "willow" then
        return nil
    end
    local updater = player.components.skilltreeupdater
    if updater ~= nil then
        if updater:IsActivated("willow_allegiance_lunar_fire") then
            return "lunar"
        elseif updater:IsActivated("willow_allegiance_shadow_fire") then
            return "shadow"
        end
    end
    return "normal"
end

return M
