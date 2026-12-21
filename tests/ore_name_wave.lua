package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local Language = require("randomforge/language")
local Catalog = require("randomforge/meteors/catalog")
for family in pairs(Catalog.Families) do
    for tier = 1, 3 do
        assert(Catalog.OreTier(Catalog.OrePrefab(family, tier)) == tier)
    end
end
assert(Catalog.OreTier(Catalog.Rock) == nil and Catalog.OreTier("rf_meteor_other_3") == nil)
assert(Catalog.OreGrade(1) == "凡品" and Catalog.OreGrade(2) == "珍品")
Language.Configure("en")
assert(Catalog.OreGrade(3) == "Mythic")
Language.Configure("zh")

TUNING = { SWORD_LUNARPLANT_PLANAR_DAMAGE = 20, ARMOR_LUNARPLANT_PLANAR_DEF = 10 }
local OreInfo = require("randomforge/presentation/ore_info")
for family in pairs(Catalog.Families) do
    for tier = 1, 3 do
        local info = assert(OreInfo.Describe(Catalog.OrePrefab(family, tier)))
        assert(info:find("品质：「" .. Catalog.OreGrade(tier) .. "」", 1, true))
        assert(info:find("适配：", 1, true) and info:find("精炼效果：", 1, true))
    end
end
assert(OreInfo.Describe("unknown") == nil)
assert(OreInfo.Describe("rf_meteor_mosaic_2"):find("适配：武器", 1, true))
assert(OreInfo.Describe("rf_meteor_marsh_3"):find("适配：有防水属性的盔甲", 1, true))
assert(OreInfo.Describe("rf_meteor_grass_1"):find("适配：武器、盔甲", 1, true))
assert(OreInfo.Describe("rf_meteor_mosaic_2"):find("普通伤害 +10%", 1, true))
Language.Configure("en")
local english = OreInfo.Describe("rf_meteor_mosaic_2")
assert(english:find("Quality: 「Rare」", 1, true) and english:find("Normal damage +10%", 1, true))
Language.Configure("zh")

local function text_widget(font, size)
    local text = { font = font, size = size, shown = true, children = {}, colour = { 1, 1, 1, 1 } }
    function text:AddChild(child)
        self.children[#self.children + 1] = child
        return child
    end
    function text:SetClickable() end
    function text:SetFont(value)
        self.font = value
    end
    function text:SetSize(value)
        self.size = value
    end
    function text:GetSize()
        return self.size
    end
    function text:SetString(value)
        self.string = value
    end
    function text:GetString()
        return self.string
    end
    function text:GetRegionSize()
        local _, newlines = self.string:gsub("\n", "")
        return #self.string, self.size * (newlines + 1)
    end
    function text:SetPosition(x, y)
        self.x = x
        self.y = y
    end
    function text:Show()
        self.shown = true
    end
    function text:Hide()
        self.shown = false
    end
    function text:GetColour()
        return self.colour
    end
    function text:SetColour(r, g, b, a)
        self.colour = type(r) == "table" and r or { r, g, b, a }
        self.alpha = self.colour[4]
    end
    function text:SetAlpha(a)
        self.alpha = a
    end
    return text
end
package.loaded["widgets/text"] = text_widget

local function ore(tier, name)
    return {
        prefab = Catalog.OrePrefab("rocky", tier),
        IsValid = function()
            return true
        end,
        GetDisplayName = function()
            return name
        end,
    }
end

local OreNameWave = require("randomforge/presentation/ore_name_wave")
local mythic = ore(3, "裂山髓")
local rare = ore(2, "铁脉晶")
local tooltip, ground, hud_under_mouse
TheInput = {
    GetWorldEntityUnderMouse = function()
        return ground
    end,
    GetHUDEntityUnderMouse = function()
        return hud_under_mouse
    end,
}
local native = text_widget("font", 30)
local owner = {
    HUD = { controls = {
        GetTooltip = function()
            return tooltip
        end,
    } },
    components = { playercontroller = { GetHoverTextOverride = function() end } },
    _rf_ui_hover_tile = { focus = true, item = mythic },
}
local hoverer = { owner = owner, shown = true, text = native }
local line = mythic:GetDisplayName()
function hoverer:OnUpdate()
    self.str = line
    native:SetString(line)
    native:SetColour(1, 1, 1, 1)
    return "native result"
end

OreNameWave.Install(hoverer)
tooltip = line
assert(hoverer:OnUpdate(0) == "native result")
assert(native.alpha == 0 and native:GetString() == line and #native.children == 5)
assert(native.children[2]:GetString() == "裂" and native.children[3]:GetString() == "山")
assert(native.children[4]:GetString() == "髓")
assert(native.children[2]:GetColour()[1] ~= native.children[3]:GetColour()[1])
local red = native.children[2]:GetColour()[1]
hoverer:OnUpdate(0.5)
assert(#native.children == 5 and native.children[2]:GetColour()[1] ~= red)

line = line .. "\nInspect"
hoverer:OnUpdate(0)
assert(native.alpha == 0 and native.children[2].shown and native:GetString() == line)
assert(native.children[6]:GetString() == "Inspect" and native.children[6].y < native.children[2].y)

line = rare:GetDisplayName()
owner._rf_ui_hover_tile.item = rare
hoverer:OnUpdate(0.5)
assert(native.alpha == 0 and native.children[2]:GetString() == "铁脉晶")
local yellow = native.children[2]:GetColour()
assert(yellow[1] == 1 and yellow[2] == 0.90 and yellow[3] == 0.55)
hoverer:OnUpdate(0.5)
assert(native.children[2]:GetColour()[2] == yellow[2] and not native.children[6].shown)

local common = ore(1, "灰铁矿")
line = common:GetDisplayName()
owner._rf_ui_hover_tile.item = common
hoverer:OnUpdate(0)
assert(native.alpha == 1 and not native.children[2].shown)

tooltip = nil
ground = mythic
line = "Pick up " .. mythic:GetDisplayName()
hoverer:OnUpdate(0)
assert(native.alpha == 0 and native.children[1]:GetString() == "Pick up ")
hud_under_mouse = {}
hoverer:OnUpdate(0)
assert(native.alpha == 1 and not native.children[2].shown)
print("Meteor ore quality labels and hover animation passed.")
