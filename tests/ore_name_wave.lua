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
assert(OreInfo.Describe("rf_meteor_mosaic_2"):find("适配：近战武器", 1, true))
assert(OreInfo.Describe("rf_meteor_dragonfly_1"):find("适配：近战武器", 1, true))
assert(OreInfo.Describe("rf_meteor_marsh_3"):find("适配：有防水属性的盔甲", 1, true))
assert(OreInfo.Describe("rf_meteor_grass_1"):find("适配：武器、盔甲", 1, true))
assert(OreInfo.Describe("rf_meteor_mosaic_2"):find("普通伤害 +10%", 1, true))
Language.Configure("en")
local english = OreInfo.Describe("rf_meteor_mosaic_2")
assert(english:find("Quality: 「Rare」", 1, true) and english:find("Normal damage +10%", 1, true))
Language.Configure("zh")

local Widget = {}
function Widget._ctor(self)
    self.children = {}
    self.shown = true
end
function Widget:AddChild(child)
    self.children[#self.children + 1] = child
    return child
end
function Widget:SetPosition(x, y)
    self.x, self.y = x, y
end
function Widget:Show()
    self.shown = true
end
function Widget:Hide()
    self.shown = false
end
function Widget:StartUpdating()
    self.updating = true
end
function Widget:StopUpdating()
    self.updating = false
end
function Widget:SetClickable() end
function Class(base, ctor)
    local class = setmetatable({}, { __index = base })
    return setmetatable(class, {
        __index = base,
        __call = function(_, ...)
            local instance = setmetatable({}, { __index = class })
            ctor(instance, ...)
            return instance
        end,
    })
end
package.loaded["widgets/widget"] = Widget

local function text_widget(font, size)
    local text = setmetatable(
        { font = font, size = size, shown = true, children = {}, colour = { 1, 1, 1, 1 } },
        { __index = Widget }
    )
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
        local _, newlines = (self.string or ""):gsub("\n", "")
        return #(self.string or ""), self.size * (newlines + 1)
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

local QualityText = require("randomforge/presentation/quality_text")
local styled = QualityText()
styled:SetContent("任意 ABC", 3, "font", 30, nil, true)
assert(styled.updating and #styled.labels == 6)
assert(styled.labels[1]:GetString() == "任" and styled.labels[2]:GetString() == "意")
local red = styled.labels[1]:GetColour()[1]
styled:OnUpdate(0.5)
assert(styled.labels[1]:GetColour()[1] ~= red)
styled:SetContent("Rare", 2, "font", 30, nil, true)
assert(not styled.updating and styled.labels[1]:GetString() == "Rare" and not styled.labels[2].shown)
assert(styled.labels[1]:GetColour()[2] == 0.90)
styled:SetContent("Plain", 1, "font", 30, { 0.5, 0.6, 0.7, 1 })
assert(styled.labels[1]:GetColour()[1] == 0.5)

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
local mythic, rare = ore(3, "裂山髓"), ore(2, "铁脉晶")
local tooltip, ground, hud_under_mouse
TheInput = {
    ControllerAttached = function()
        return false
    end,
    IsKeyDown = function(_, key)
        return key == KEY_SHIFT
    end,
    GetWorldEntityUnderMouse = function()
        return ground
    end,
    GetHUDEntityUnderMouse = function()
        return hud_under_mouse
    end,
}
local native = text_widget("font", 30)
local owner = {
    IsActionsVisible = function()
        return true
    end,
    HUD = { controls = {
        GetTooltip = function()
            return tooltip
        end,
    } },
    components = {
        playercontroller = {
            UsingMouse = function()
                return true
            end,
            GetHoverTextOverride = function() end,
        },
    },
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
assert(native.alpha == 0 and native:GetString() == line)
local title = native.children[2]
assert(title.value == "裂山髓" and title.tier == 3)
red = title.labels[1]:GetColour()[1]
hoverer:OnUpdate(0.5)
assert(title.labels[1]:GetColour()[1] ~= red)

line = mythic:GetDisplayName() .. "\n" .. assert(OreInfo.Describe(mythic.prefab))
hoverer:OnUpdate(0)
local grade = native.children[5]
assert(grade.value == "「神品」" and grade.tier == 3)
assert(native.children[4].value == "品质：")
assert(native.children[6].tier == nil and native.children[6].value:find("适配：", 1, true))
line = rare:GetDisplayName() .. "\n" .. assert(OreInfo.Describe(rare.prefab))
owner._rf_ui_hover_tile.item = rare
hoverer:OnUpdate(0)
assert(native.children[2].tier == 2 and native.children[5].value == "「珍品」")
assert(native.children[5].labels[1]:GetColour()[2] == 0.90)

local common = ore(1, "灰铁矿")
line = common:GetDisplayName()
owner._rf_ui_hover_tile.item = common
hoverer:OnUpdate(0)
assert(native.alpha == 1 and not native.children[2].shown)
tooltip, ground = nil, mythic
line = "Pick up " .. mythic:GetDisplayName()
hoverer:OnUpdate(0)
assert(native.alpha == 0 and native.children[1].value == "Pick up ")
hud_under_mouse = {}
hoverer:OnUpdate(0)
assert(native.alpha == 1 and not native.children[2].shown)

local function assert_labels_hidden(reason)
    for _, label in ipairs(native.children) do
        assert(not label.shown, reason)
    end
    assert(native.alpha == 1, reason .. " restores native text")
end

hud_under_mouse = nil
line = mythic:GetDisplayName() .. "\n" .. assert(OreInfo.Describe(mythic.prefab))
hoverer:OnUpdate(0)
local allocated_labels = #native.children
assert(native.alpha == 0 and allocated_labels > 0)
hoverer:OnUpdate(0.25)
assert(#native.children == allocated_labels, "stable frames reuse the existing overlay widgets")

hoverer.forcehide = true
hoverer:OnUpdate(0)
assert_labels_hidden("forcehide clears the overlay")
hoverer.forcehide = false
hoverer:OnUpdate(0)
assert(native.alpha == 0)

ground = {
    IsValid = function()
        return false
    end,
}
hoverer:OnUpdate(0)
assert_labels_hidden("an invalid target clears the overlay")

ground = mythic
hoverer:OnUpdate(0)
hoverer.isFE = true
hoverer:OnUpdate(0)
assert_labels_hidden("front-end state clears the overlay")
hoverer.isFE = false
hoverer:OnUpdate(0)
native.shown = false
hoverer:OnUpdate(0)
assert_labels_hidden("a hidden native tooltip clears the overlay")
native.shown = true
hoverer:OnUpdate(0)
assert(native.alpha == 0 and #native.children == allocated_labels, "reactivation reuses the same widget set")

KEY_SHIFT = 7
package.loaded["randomforge/equipment/quality_rules"] = {
    qualities = {},
    Adapter = function()
        return nil
    end,
}
package.loaded["randomforge/equipment/identity_state"] = { Read = function() end }
package.loaded["randomforge/history/history_state"] = { Read = function() end }
package.loaded["randomforge/presentation/display_state"] = { Get = function() end, Request = function() end }
package.loaded["randomforge/presentation/tooltip"] = {
    Format = function()
        return ""
    end,
}
package.loaded["randomforge/refinement/slot_rules"] = { Get = function() end }
package.loaded["randomforge/refinement/reforge"] = {
    prefab = "rf_reforge",
    CanOffer = function()
        return false
    end,
}
package.loaded["randomforge/presentation/ledger_client"] = { RankLine = function() end }
local NativeHover = require("randomforge/presentation/native_hover")
local combined_text = text_widget("font", 30)
local combined_line = "Pick up " .. mythic:GetDisplayName()
local combined_hoverer = {
    owner = owner,
    shown = true,
    text = combined_text,
    OnUpdate = function(self)
        self.str = combined_line
        combined_text:SetString(combined_line)
        combined_text:SetColour(1, 1, 1, 1)
    end,
}
NativeHover.InstallHoverer(combined_hoverer)
OreNameWave.Install(combined_hoverer)

local function assert_visible_details(expanded)
    local shown = {}
    for _, label in ipairs(combined_text.children) do
        if label.shown then
            shown[#shown + 1] = label.value
        end
    end
    local rendered = table.concat(shown, "\n")
    assert(combined_text.alpha == 0 and rendered:find(mythic:GetDisplayName(), 1, true), "the overlay shows the title")
    for _, label in ipairs({ "品质：", "「神品」", "适配：", "精炼效果：" }) do
        local visible = rendered:find(label, 1, true) ~= nil
        assert(visible == expanded, "unexpected visibility in the ore overlay for " .. label)
    end
end

combined_hoverer:OnUpdate(0)
assert_visible_details(true)
local expanded_children = #combined_text.children

TheInput.IsKeyDown = function()
    return false
end
combined_hoverer:OnUpdate(0)
assert_visible_details(false)
assert(#combined_text.children == expanded_children)
TheInput.IsKeyDown = function(_, key)
    return key == KEY_SHIFT
end
combined_hoverer:OnUpdate(0)
assert_visible_details(true)
assert(#combined_text.children == expanded_children, "expanded ore overlay widgets are reused")
print("Meteor ore quality labels and hover animation passed.")
