return function(world, prefab)
    if not world.ismastersim or not world.ismastershard then
        return
    end
    world:ListenForEvent("ms_newplayerspawned", function(_, player)
        local spawner = world.components.playerspawner
        local inventory = player.components.inventory
        if inventory ~= nil and spawner ~= nil and spawner:IsPlayersInitialSpawn(player) then
            local book = SpawnPrefab(prefab)
            if book ~= nil then
                inventory:GiveItem(book, nil, player:GetPosition())
            end
        end
    end)
end
