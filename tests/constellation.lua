package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local Profiles = require("randomforge/presentation/fx_profiles")
local Render = require("randomforge/presentation/glint_render")
local Cosmetics = require("randomforge/presentation/cosmetics")
local Rules = require("randomforge/equipment/quality_rules")
local Workshop = require("randomforge/compat/workshop_equipment")
local now, live = 0, {}

function GetTime()
    return now
end

local function noop() end

function CreateEntity()
    local inst = { GUID = #live + 1, distance = 0 }
    function inst:IsValid()
        return not self.removed
    end
    function inst:Remove()
        assert(not self.removed, "removed twice")
        self.removed = true
    end
    function inst:HasTag(tag)
        return tag == "playerghost" and self.ghost == true
    end
    function inst:GetDistanceSqToInst()
        return self.distance ^ 2
    end
    function inst:DoPeriodicTask(_, update)
        return {
            Run = update,
            Cancel = function(task)
                task.canceled = true
            end,
        }
    end
    inst.AddTag = noop
    inst.entity = {
        IsVisible = function()
            return not inst.hidden
        end,
        SetParent = noop,
        AddTransform = function()
            inst.Transform = {
                GetWorldPosition = function()
                    return 100, 0, 200
                end,
                SetPosition = function(_, x, y, z)
                    assert(inst.Follower == nil)
                    assert(math.abs(x - 100) < 2 and y >= 0 and math.abs(z - 200) < 2)
                end,
            }
        end,
        AddFollower = function()
            inst.Follower = {
                FollowSymbol = function(_, _, anchor, x, y, _, _, _, index)
                    assert(anchor ~= nil and index == nil and math.abs(x) < 180 and math.abs(y) < 400)
                    inst.follow_x, inst.follow_y, inst.follow_anchor = x, y, anchor
                end,
            }
        end,
        AddAnimState = function()
            inst.AnimState = {
                SetBank = noop,
                SetBuild = noop,
                PlayAnimation = noop,
                Pause = noop,
                SetFinalOffset = noop,
                SetLightOverride = noop,
                SetBloomEffectHandle = noop,
                SetFrame = noop,
                SetScale = noop,
                SetMultColour = noop,
            }
        end,
    }
    live[#live + 1] = inst
    return inst
end

local function new_group(key, prefab, kind, slot, anchor)
    local group =
        { key = key, profile = assert(Profiles.Get(prefab)), kind = kind, phase = 0, slot = slot, anchor = anchor }
    if kind == "ground" then
        group.item = CreateEntity()
        group.item.entity:AddTransform()
    else
        group.owner = CreateEntity()
    end
    Render.groups[key] = group
    return group
end

local function sprite_count()
    local count = 0
    for _, inst in ipairs(live) do
        if inst.AnimState and inst:IsValid() then
            assert(not inst.persists and inst.Network == nil)
            count = count + 1
        end
    end
    return count
end

ThePlayer = CreateEntity()
TheWorld = CreateEntity()
local weapon = new_group("weapon", "voidcloth_scythe", "weapon", "weapon", "swap_object")
local helm = new_group("head", "voidclothhat", "armor", "head", "headbase_hat")
local armor = new_group("body", "armorwood", "armor", "body", "swap_body")
Render.RefreshBudget()
assert(#weapon.gems == 10 and #helm.links == 6 and #armor.gems == 14 and #armor.sparks == 8 and #armor.links == 8)
assert(weapon.gems[1].Follower and Render.ActiveCount() == 3 and sprite_count() == 80)

local star = weapon.gems[1]
local start_x, start_y = star.follow_x, star.follow_y
now = 1
weapon.task.Run()
assert(star.follow_x ~= start_x or star.follow_y ~= start_y)
for i = 1, 5 do
    local extra = new_group("extra" .. i, "spear", "weapon", "weapon", "swap_object")
    extra.owner.distance = i
end
local culled_star = weapon.gems[10]
local ground = new_group("ground", "spear", "ground")
Render.RefreshBudget()
assert(Render.ActiveCount() == 8 and sprite_count() <= Render.sprite_limit and not culled_star:IsValid())
assert(weapon.gems[1] == star and #weapon.gems == 5)
assert(ground.gems[1].Follower == nil)

helm.owner.ghost = true
local removed_link, old_task = helm.links[1], helm.task
old_task.Run()
assert(not removed_link:IsValid() and old_task.canceled and not helm.active)
local band_star = armor.gems[1]
Render.Reset()
assert(Render.GroupCount() == 0 and sprite_count() == 0 and Render.ticker == nil and not band_star:IsValid())

local watch = new_group("watch", "pocketwatch_weapon", "weapon", "weapon", "swap_object")
Render.RefreshBudget()
assert(watch.gems[#watch.gems].follow_y > watch.gems[1].follow_y, "watch hangs below the hand")
Render.Reset()

local shield = new_group("shield", "wathgrithr_shield", "weapon", "weapon", "lantern_overlay")
local pose = "idle"
shield.owner.AnimState = {
    IsCurrentAnimation = function(_, name)
        return name == pose
    end,
}
Render.RefreshBudget()
local shield_star = shield.gems[1]
assert(shield_star.follow_anchor == "lantern_overlay")
for _, animation in ipairs({ "shieldparry_pre", "shieldparry_loop", "shieldparryblock", "shieldparry_pst" }) do
    pose = animation
    shield.task.Run()
    assert(shield_star.follow_anchor == "swap_shield")
end
pose = "idle"
shield.task.Run()
assert(shield_star.follow_anchor == "lantern_overlay" and shield.gems[1] == shield_star)
Render.Reset()

local function net_value(value)
    return {
        value = function()
            return value
        end,
    }
end

local item = CreateEntity()
item.prefab = "spear"
item.entity:AddTransform()
item._rf_state_entity = {
    IsValid = function()
        return true
    end,
    _bound_owner = item,
    _ruleset = net_value(1),
}
local owner = CreateEntity()
local inventory = {}
function inventory:GetEquippedItem(slot)
    return slot == "hands" and item or nil
end

owner.components = { inventory = inventory }
for quality = 7, 8 do
    for strength = 0, 10 do
        item._rf_state_entity._code = net_value(Rules.Encode(quality, strength))
        local shows = quality == 8
        assert(Cosmetics.HasAny(owner) == shows, "equipped visibility depends only on quality")
        assert(Render.IsQualifiedItem(item) == shows, "ground visibility depends only on quality")
        Render.RegisterGroundItem(item)
        assert((Render.ActiveCount() == 1) == shows)
    end
end
item._rf_state_entity._code = net_value(Rules.Encode(7, 10))
Render.RefreshGround()
assert(Render.ActiveCount() == 0, "a lower quality drops its existing ground effect")
Render.Reset()

assert(Profiles.Get("lighter").id == 43 and Profiles.Get("ghostflowerhat").id == 44)
Workshop.Register({
    "workshop-1909182187",
    "workshop-1392778117",
    "workshop-2039181790",
    "workshop-3360553731",
    "workshop-1965741394",
})
for prefab, adapter in pairs(Rules.adapters) do
    local profile = assert(Profiles.Get(prefab), prefab)
    assert(Profiles.ById(profile.id) == profile and profile.ground)
    assert(profile.kind == (adapter == "fixed_armor" and "armor" or "weapon"))
end
assert(Profiles.Get("unknown_item") == nil)
print("Ultimate weapon, helmet and body constellations passed lifecycle and sprite budgets.")
