local Rules = require("randomforge/equipment/quality_rules")
local State = require("randomforge/equipment/lighter_state")
local Burn = require("randomforge/equipment/lighter_burn")
local Bernie = require("randomforge/equipment/lighter_bernie")
local Effects = require("randomforge/presentation/lighter_effects")

local M = {}

local function extinguish(item)
    item.components.burnable:Extinguish()
    Effects.ClearHeldFlame(item)
    if item.components.channelcastable ~= nil then
        item:RemoveComponent("channelcastable")
    end
end

function M.InstallItem(item)
    if item._rf_lighter_fuel_installed then
        return
    end
    item._rf_lighter_fuel_installed = true
    local c = item.components
    local fuel, equipped = c.fueled, c.equippable
    local on_equip = equipped.onequipfn
    local section, depleted = fuel.sectionfn, fuel.depleted
    local pre_load, on_load = item.OnPreLoad, item.OnLoad
    local native_attack, native_ignite, native_skill_refresh =
        c.weapon.onattack, c.burnable.Ignite, item._onskillrefresh
    local loading_forged, native_light

    -- Fuel and forge identity have independent component load order. Recognize
    -- a valid forged save before a zero fuel load reaches native removal.
    item.OnPreLoad = function(inst, data, ...)
        loading_forged = data ~= nil and Rules.ValidateRecord(data.rf_identity, inst.prefab)
        if pre_load ~= nil then
            pre_load(inst, data, ...)
        end
    end
    item.OnLoad = function(inst, ...)
        loading_forged = nil
        if on_load ~= nil then
            on_load(inst, ...)
        end
    end

    local function go_empty(inst, announce)
        local wearer = State.GetWearer(inst)
        inst:AddTag("broken")
        State.InvalidateCombat(inst)
        extinguish(inst)
        fuel:StopConsuming()
        if c.lighter ~= nil then
            native_light = c.lighter.onlight
            inst:RemoveComponent("lighter")
        end
        Burn.Clear(inst)
        Bernie.ClearGuard(wearer)
        inst:PushEvent("randomforge_dirty")
        if announce and wearer ~= nil then
            -- Native exhaustion removes the item first. Keeping it equipped
            -- preserves the announcement without activating auto-replacement.
            wearer:PushEvent("itemranout", {
                prefab = inst.prefab,
                equipslot = equipped.equipslot,
                announce = "ANNOUNCE_TORCH_OUT",
            })
        end
    end

    local function refill(inst)
        inst:RemoveTag("broken")
        if c.lighter == nil then
            inst:AddComponent("lighter")
            c.lighter:SetOnLightFn(native_light)
        end
        local wearer = State.GetWearer(inst)
        if wearer ~= nil and not wearer:HasTag("equipmentmodel") and on_equip ~= nil then
            -- The native equip callback also restores the attuned-lighter skill.
            on_equip(inst, wearer)
        end
        inst:PushEvent("randomforge_dirty")
    end

    fuel:SetSectionCallback(function(new, old, inst, ...)
        if loading_forged or State.Record(inst) ~= nil then
            if new == 0 then
                go_empty(inst, not loading_forged and old > 0 and not inst:HasTag("broken"))
                return
            elseif old == 0 and inst:HasTag("broken") then
                refill(inst)
            end
        end
        if section ~= nil then
            section(new, old, inst, ...)
        end
    end)
    fuel:SetDepletedFn(function(inst)
        if State.Record(inst) == nil and not loading_forged and depleted ~= nil then
            depleted(inst)
        end
    end)

    if native_ignite ~= nil then
        c.burnable.Ignite = function(component, ...)
            if not item:HasTag("broken") then
                return native_ignite(component, ...)
            end
        end
    end
    c.weapon:SetOnAttack(function(inst, ...)
        if not inst:HasTag("broken") and native_attack ~= nil then
            return native_attack(inst, ...)
        end
    end)
    if native_skill_refresh ~= nil then
        item._onskillrefresh = function(...)
            if not item:HasTag("broken") then
                return native_skill_refresh(...)
            end
        end
    end
    equipped:SetOnEquip(function(inst, wearer, ...)
        if inst:HasTag("broken") then
            -- Native equip still sets the hand symbol and skin. The empty
            -- table keeps it from spawning a flame or its light entity.
            inst.fires = {}
            if on_equip ~= nil then
                on_equip(inst, wearer, ...)
            end
            extinguish(inst)
        elseif on_equip ~= nil then
            on_equip(inst, wearer, ...)
        end
    end)
    item:ListenForEvent("onremove", Burn.Clear)
end

return M
