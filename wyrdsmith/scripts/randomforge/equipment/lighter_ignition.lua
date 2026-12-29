local M = {}

local function protect_loot(target, burnable, lootdropper)
    local drop_loot, spawn_loot = lootdropper.DropLoot, lootdropper.SpawnLootPrefab
    local is_burning = burnable.IsBurning
    local active = true
    local heat_guards = {}
    local drop, spawn
    local function clear()
        active = false
        if lootdropper.DropLoot == drop then
            lootdropper.DropLoot = drop_loot
        end
        if lootdropper.SpawnLootPrefab == spawn then
            lootdropper.SpawnLootPrefab = spawn_loot
        end
        for propagator, guard in pairs(heat_guards) do
            if propagator.AddHeat == guard.wrapper then
                propagator.AddHeat = guard.original
            end
        end
        target:RemoveEventCallback("onextinguish", clear)
        target:RemoveEventCallback("onremove", clear)
    end

    local function is_elemental_fire()
        return active and target.components.burnable == burnable and is_burning(burnable)
    end

    local restore_classification
    drop = function(self, pt, prefabs, ...)
        if not is_elemental_fire() then
            return drop_loot(self, pt, prefabs, ...)
        end

        -- Generate normal loot before suppressing the native cooking/ash check.
        prefabs = prefabs or self:GenerateLoot()
        local previous_restore = restore_classification
        local burning, has_tag = burnable.IsBurning, target.HasTag
        local function unburnt(inst, tag)
            return tag ~= "burnt" and has_tag(inst, tag)
        end
        local function not_burning()
            return false
        end
        local function restore()
            if burnable.IsBurning == not_burning then
                burnable.IsBurning = burning
            end
            if target.HasTag == unburnt then
                target.HasTag = has_tag
            end
            restore_classification = previous_restore
        end
        restore_classification = restore
        burnable.IsBurning = not_burning
        target.HasTag = unburnt
        local ok, result = pcall(drop_loot, self, pt, prefabs, ...)
        if restore_classification == restore then
            restore()
        end
        if not ok then
            error(result, 0)
        end
        return result
    end

    spawn = function(self, ...)
        if restore_classification ~= nil then
            restore_classification()
        end
        if not is_elemental_fire() then
            return spawn_loot(self, ...)
        end

        -- The native spawn path starts smoldering independently of DropLoot.
        local controlled_burn = burnable.GetControlledBurn
        local function no_controlled_burn() end
        burnable.GetControlledBurn = no_controlled_burn
        local ok, loot = pcall(spawn_loot, self, ...)
        if burnable.GetControlledBurn == no_controlled_burn then
            burnable.GetControlledBurn = controlled_burn
        end
        if not ok then
            error(loot, 0)
        end
        local propagator = loot ~= nil and loot.components.propagator or nil
        if propagator ~= nil and heat_guards[propagator] == nil and is_elemental_fire() then
            -- A burning corpse can still emit heat after spawning its loot.
            local add_heat = propagator.AddHeat
            local function guard(component, amount, source, ...)
                if source ~= target or not is_elemental_fire() then
                    return add_heat(component, amount, source, ...)
                end
            end
            heat_guards[propagator] = { original = add_heat, wrapper = guard }
            propagator.AddHeat = guard
        end
        return loot
    end

    lootdropper.DropLoot, lootdropper.SpawnLootPrefab = drop, spawn
    target:ListenForEvent("onextinguish", clear)
    target:ListenForEvent("onremove", clear)
end

function M.ProtectAttack(native_attack, item, attacker, target, ...)
    if not target:IsValid() then
        return native_attack(item, attacker, target, ...)
    end
    local burnable, lootdropper = target.components.burnable, target.components.lootdropper
    if burnable == nil or lootdropper == nil or burnable:IsBurning() or target:HasTag("burnt") then
        return native_attack(item, attacker, target, ...)
    end

    local function on_ignite(_, data)
        if
            data ~= nil
            and data.source == attacker
            and target.components.burnable == burnable
            and target.components.lootdropper == lootdropper
            and burnable:IsBurning()
        then
            target:RemoveEventCallback("onignite", on_ignite)
            protect_loot(target, burnable, lootdropper)
        end
    end
    target:ListenForEvent("onignite", on_ignite)
    local ok, result = pcall(native_attack, item, attacker, target, ...)
    target:RemoveEventCallback("onignite", on_ignite)
    if not ok then
        error(result, 0)
    end
    return result
end

return M
