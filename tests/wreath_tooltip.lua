package.path = "wyrdsmith/scripts/?.lua;" .. package.path
package.loaded.json = {}

local Rules = require("randomforge/equipment/quality_rules")
local Hover = require("randomforge/presentation/native_hover")
local Controller = require("randomforge/presentation/controller_info")
local Language = require("randomforge/language")

EQUIPSLOTS = { HEAD = "head" }
KEY_SHIFT = 10
CONTROL_CAM_AND_INV_MODIFIER = 11
local controller, expanded = false, true
TheInput = {
    ControllerAttached = function()
        return controller
    end,
    IsKeyDown = function(_, key)
        return key == KEY_SHIFT and expanded
    end,
    IsControlPressed = function(_, control)
        return control == CONTROL_CAM_AND_INV_MODIFIER and expanded
    end,
}

local function netvar(value)
    return {
        value = function()
            return value
        end,
    }
end
local function valid()
    return true
end
local function make_wreath(quality, strength)
    local crown = { prefab = "ghostflowerhat", IsValid = valid }
    crown._rf_state_entity = {
        _ruleset = netvar(1),
        _code = netvar(Rules.Encode(quality, strength)),
        _bound_owner = crown,
        IsValid = valid,
    }
    return crown
end

local crown = make_wreath(8, 10)
local equipped = crown
local tags = {}
local player = {
    prefab = "wendy",
    HasTag = function(_, tag)
        return tags[tag] == true
    end,
    replica = {
        inventory = {
            GetEquippedItem = function(_, slot)
                assert(slot == EQUIPSLOTS.HEAD)
                return equipped
            end,
        },
    },
}

local tile = {
    focus = true,
    item = crown,
    GetDescriptionString = function()
        return "花冠"
    end,
    UpdateTooltip = function(self)
        self.description = self:GetDescriptionString()
    end,
}
Hover.InstallTile(tile)
local function expect(actual, present, absent)
    for _, part in ipairs(present) do
        assert(actual:find(part, 1, true), "missing " .. part .. " in " .. actual)
    end
    for _, part in ipairs(absent) do
        assert(not actual:find(part, 1, true), "unexpected " .. part .. " in " .. actual)
    end
end

local general = { "佩戴时回理智 +50%", "铸造者" }
local exclusive = { "灵药", "阿比盖尔", "暗影亲和", "月亮亲和", "月亮印记" }
expect(Hover.FormatItem(crown), general, exclusive)
ThePlayer = player
player.prefab = "wilson"
tags.ghostfriend_summoned = true
tags.player_lunar_aligned = true
expect(Hover.FormatItem(crown), general, exclusive)
player.prefab = "wendy"
local other_crown = make_wreath(8, 10)
equipped = other_crown
expect(Hover.FormatItem(crown), general, exclusive)
equipped = nil
expect(Hover.FormatItem(crown), general, exclusive)

equipped = crown
tags.ghostfriend_summoned = false
tags.player_lunar_aligned = false
tile:UpdateTooltip()
expect(
    tile.description,
    { "佩戴时回理智 +50%", "灵药时长 +25%", "阿比盖尔：最大生命 +100%" },
    { "暗影亲和", "月亮亲和", "月亮印记" }
)
tags.player_lunar_aligned = true
Hover.RefreshTile(tile)
expect(
    tile.description,
    { "位面伤害 +18 · 位面防御 +20", "易伤 +15% · 队伍位伤 +5" },
    { "暗影亲和" }
)
local lunar_description = tile.description
tags.ghostfriend_summoned = true
Hover.RefreshTile(tile)
assert(tile.description == lunar_description, "summoning does not change applicable bonuses")
tags.player_lunar_aligned = false
tags.player_shadow_aligned = true
tags.ghostfriend_summoned = false
Hover.RefreshTile(tile)
expect(tile.description, { "普攻 +34%", "暗影亲和减伤 40%" }, { "月亮亲和", "月亮印记" })
tags.playerghost = true
Hover.RefreshTile(tile)
expect(tile.description, general, exclusive)
tags.playerghost = false

controller = true
local bar = {
    open = true,
    actionstring = {},
    GetDescriptionString = function()
        return "花冠"
    end,
}
Controller.InstallInventory(bar)
expect(bar:GetDescriptionString(crown), { "暗影亲和减伤 40%" }, { "月亮亲和", "月亮印记" })
equipped = nil
expect(bar:GetDescriptionString(crown), general, exclusive)
local plain = make_wreath(2, 10)
equipped = plain
expect(
    bar:GetDescriptionString(plain),
    { "暗影亲和减伤 10%" },
    { "灵药", "阿比盖尔", "普攻", "回理智" }
)
expanded = false
TheInput.GetControllerID = function()
    return 1
end
TheInput.GetLocalizedControl = function()
    return "LB"
end
expect(bar:GetDescriptionString(plain), { "按住LB查看详情" }, exclusive)
expanded = true
Language.Configure("en")
equipped = crown
expect(
    bar:GetDescriptionString(crown),
    { "Abigail: Max Health +100%", "Shadow Affinity Damage Reduction 40%" },
    { "Lunar affinity", "Lunar mark" }
)

print("Wreath tooltip respects wearer and affinity in both summon states.")
