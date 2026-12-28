local Rules = require("randomforge/equipment/endgame_set_rules")
local Loadout = require("randomforge/equipment/endgame_set_loadout")
local Incoming = require("randomforge/equipment/endgame_set_incoming")
local Outgoing = require("randomforge/equipment/endgame_set_outgoing")
local Followup = require("randomforge/equipment/lunarplant_followup")
local LunarHat = require("randomforge/equipment/lunarplant_hat_trait")
local Shield = require("randomforge/equipment/voidcloth_shield")
local Scythe = require("randomforge/equipment/voidcloth_scythe_trait")
local VoidArmor = require("randomforge/equipment/voidcloth_armor_trait")
local VoidHat = require("randomforge/equipment/voidcloth_hat_trait")
local M = {}

local PAIRED_TAG = Rules.paired_weapon_tag

function M.Install(player)
    local c = player.components
    if
        player._rf_endgame_sets ~= nil
        or c.health == nil
        or c.inventory == nil
        or c.combat == nil
        or c.rf_vitality == nil
        or type(c.health.DoDelta) ~= "function"
        or type(c.combat.GetAttacked_Internal) ~= "function"
        or type(c.combat.DoAttack) ~= "function"
        or type(c.combat.CalcDamage) ~= "function"
    then
        return
    end
    local state = {
        shield = {},
        scythe = {},
        followup = {},
        lunar_hat = {},
        lunar_armor = {},
        void_hat = {},
        void_armor = {},
    }
    player._rf_endgame_sets = state
    local function set_paired_weapon(weapon)
        if weapon == state.enhanced then
            return
        end
        if state.enhanced ~= nil and state.enhanced:IsValid() then
            state.enhanced:RemoveTag(PAIRED_TAG)
        end
        state.enhanced = weapon
        if weapon ~= nil then
            weapon:AddTag(PAIRED_TAG)
        end
    end
    local function refresh()
        local now, gear = GetTime(), Loadout.Read(c.inventory)
        local alive = not c.health:IsDead() and not player:HasTag("playerghost")
        local weapon = alive and gear.weapon or nil
        local void_pair, lunar_pair = alive and gear.void_pair or 0, alive and gear.lunar_pair or 0
        local lunar_head = alive and gear.lunar_head > 2 and gear.head or nil
        local void_head = alive and gear.void_head > 2 and gear.head or nil
        local void_head_quality = void_head ~= nil and gear.void_head or 0
        local void_body = alive and gear.void_body > 2 and gear.body or nil
        -- A different armor piece starts with empty pending effects. Keep the
        -- cooldown on the wearer so swaps cannot refresh it.
        if lunar_head ~= state.lunar_head then
            LunarHat.ClearPending(state.lunar_hat)
            state.lunar_head = lunar_head
        end
        if void_body ~= state.void_body then
            VoidArmor.ClearPending(state.void_armor)
            state.void_body = void_body
        end
        if void_head ~= state.void_head or void_head_quality ~= state.void_head_quality then
            VoidHat.ClearPending(state.void_hat, player)
            state.void_head, state.void_head_quality = void_head, void_head_quality
        end
        Shield.Refresh(state.shield, c.rf_vitality, void_pair, now)
        Followup.Refresh(state.followup, lunar_pair, now)
        Scythe.Refresh(
            state.scythe,
            weapon ~= nil and weapon.prefab == Rules.void.weapon and weapon or nil,
            gear.weapon_quality,
            void_pair > 2,
            now
        )
        VoidHat.Update(state.void_hat, player, void_head_quality, now)
        local enhanced = weapon ~= nil
                and gear.weapon_quality > 2
                and ((weapon.prefab == Rules.lunar.weapon and lunar_pair > 2) or (weapon.prefab == Rules.void.weapon and void_pair > 2))
                and weapon
            or nil
        set_paired_weapon(enhanced)
    end
    Incoming.Install(player, state)
    Outgoing.Install(player, state)
    player:ListenForEvent("equip", refresh)
    player:ListenForEvent("unequip", refresh)
    player:ListenForEvent("death", refresh)
    player:ListenForEvent("ms_becameghost", refresh)
    player:ListenForEvent("onremove", function()
        set_paired_weapon(nil)
    end)
    refresh()
    player:DoPeriodicTask(0.25, refresh)
end

return M
