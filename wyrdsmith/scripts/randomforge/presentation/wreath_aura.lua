local function clear(item)
    local fx = item._rf_wreath_aura
    if fx ~= nil and fx:IsValid() then
        fx:Remove()
    end
    item._rf_wreath_aura = nil
end

return function(item)
    local function refresh()
        local owner = item.components.equippable:IsEquipped() and item.components.inventoryitem.owner or nil
        if owner == nil or owner:HasTag("equipmentmodel") then
            clear(item)
            return
        end
        local fx = item._rf_wreath_aura
        if fx ~= nil and fx:IsValid() and fx.entity:GetParent() == owner then
            return
        end
        clear(item)
        fx = SpawnPrefab("tophat_shadow_fx")
        item._rf_wreath_aura = fx
        if fx ~= nil then
            fx.entity:SetParent(owner.entity)
            fx.Follower:FollowSymbol(owner.GUID, "swap_hat", 0, -100, 0)
        end
    end
    item:ListenForEvent("equipped", refresh)
    item:ListenForEvent("unequipped", clear)
    item:ListenForEvent("onremove", clear)
    refresh()
    return {
        refresh = refresh,
        remove = function()
            clear(item)
            item:RemoveEventCallback("equipped", refresh)
            item:RemoveEventCallback("unequipped", clear)
            item:RemoveEventCallback("onremove", clear)
        end,
    }
end
