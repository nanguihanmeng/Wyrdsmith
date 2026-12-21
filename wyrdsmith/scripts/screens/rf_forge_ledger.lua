local Screen = require("widgets/screen")
local Image = require("widgets/image")
local ImageButton = require("widgets/imagebutton")
local Text = require("widgets/text")
local Widget = require("widgets/widget")
local Templates = require("widgets/redux/templates")
local Language = require("randomforge/language")
local Rules = require("randomforge/equipment/quality_rules")
local NewBadge = require("widgets/rf_ledger_new")
local LinkFocus = require("randomforge/presentation/controller_focus")
local Paging = require("randomforge/presentation/controller_paging")

local atlas = "images/rf_forge_ledger_ui.xml"
local text_for = Language.Text
local slots_per_page = 24
local next_request = 0

local function add_text(parent, size, x, y)
    local text = parent:AddChild(Text(CHATFONT, size))
    text:SetPosition(x, y)
    text:SetColour(0.21, 0.14, 0.09, 1)
    text:SetClickable(false)
    return text
end

local function add_rule(parent, x, y, width, height, opacity)
    local rule = parent:AddChild(Image(atlas, "ranking_rule.tex"))
    rule:SetSize(width, height)
    rule:SetPosition(x, y)
    rule:SetTint(0.38, 0.25, 0.16, opacity)
    rule:SetClickable(false)
    return rule
end

local function show_rule(rule, visible)
    if visible then
        rule:Show()
    else
        rule:Hide()
    end
end

local function name(prefab)
    local recipe = AllRecipes[prefab]
    local key = recipe and recipe.nameoverride or prefab
    return STRINGS.NAMES[string.upper(key)] or prefab
end

local function show_icon(icon, prefab, size)
    local recipe = AllRecipes[prefab]
    local texture = recipe and recipe.image or prefab .. ".tex"
    local source = recipe and recipe.atlas or GetInventoryItemAtlas(texture)
    if source and TheSim:AtlasContains(source, texture) then
        icon:SetTexture(source, texture)
        icon:SetSize(size, size)
        icon:Show()
    else
        icon:Hide()
    end
end

local function button(parent, label, x, y, w, h, callback)
    local widget = parent:AddChild(Templates.StandardButton(callback, label, { w, h }))
    widget:SetPosition(x, y)
    return widget
end

local LedgerScreen = Class(Screen, function(self, book, entries, send, has_update)
    Screen._ctor(self, "RFForgeLedger")
    self.book, self.entries, self.send = book, entries, send
    self.has_update = has_update
    self.category, self.page = nil, 1
    self:AddChild(Templates.BackgroundTint())
    local root = self:AddChild(Templates.ScreenRoot())
    self.root = root
    local paper = root:AddChild(Image(atlas, "paper.tex"))
    paper:SetSize(942, 628)
    paper:SetClickable(false)
    self.catalog = root:AddChild(Widget("LedgerCatalog"))
    self.ranking = root:AddChild(Widget("LedgerRanking"))
    self.close = button(root, "×", 406, 246, 44, 34, function()
        self:Close()
    end)
    add_text(self.catalog, 46, -220, 226):SetString(text_for("现世神兵录", "The Forge Ledger"))
    self.tabs = {}
    for index, category in ipairs({ "weapon", "fixed_armor" }) do
        local tab = self.catalog:AddChild(ImageButton(atlas, "tab.tex", "tab_active.tex", "tab.tex", "tab_active.tex"))
        -- Matching normal and focus textures make ImageButton overwrite the forced image scale.
        tab.scale_on_focus = false
        tab:ForceImageSize(93, 44)
        tab:SetPosition(481, 173 - index * 53)
        tab:SetText(category == "weapon" and text_for("武器", "Weapons") or text_for("防具", "Armor"))
        tab:SetTextColour(0.21, 0.14, 0.09, 1)
        tab:SetOnClick(function()
            self.category = self.category ~= category and category or nil
            self.page = 1
            self:RefreshCatalog()
        end)
        self.tabs[category] = tab
    end
    self.tiles = {}
    for index = 1, slots_per_page do
        local cell = (index - 1) % 12
        local page_x = index <= 12 and -212 or 212
        local tile = self.catalog:AddChild(ImageButton(atlas, "slot.tex", "slot_hover.tex"))
        tile:ForceImageSize(76, 76)
        tile:SetPosition(page_x + (cell % 3 - 1) * 105, 143 - math.floor(cell / 3) * 89)
        tile.icon = tile:AddChild(Image())
        tile.icon:SetClickable(false)
        tile.flash = NewBadge(tile)
        tile:SetOnClick(function()
            if tile.entry then
                self:OpenBoard(tile.entry)
            end
        end)
        self.tiles[index] = tile
    end
    self.previous = button(self.catalog, "‹", -69, -216, 46, 32, function()
        self.page = self.page - 1
        self:RefreshCatalog()
    end)
    self.next = button(self.catalog, "›", 69, -216, 46, 32, function()
        self.page = self.page + 1
        self:RefreshCatalog()
    end)
    self.page_number = add_text(self.catalog, 21, 0, -216)

    self.back = button(self.ranking, text_for("‹ 返回", "‹ Back"), -354, 177, 88, 32, function()
        self:RefreshCatalog()
    end)
    self.equipment_icon = self.ranking:AddChild(Image())
    self.equipment_icon:SetPosition(-323, 224)
    self.equipment_icon:SetClickable(false)
    self.title = add_text(self.ranking, 36, -187, 222)
    self.damage = button(self.ranking, text_for("伤害", "Damage"), 150, 217, 105, 37, function()
        self.metric = "weapon"
        self:DrawBoard()
    end)
    self.defense = button(self.ranking, text_for("防护", "Armor"), 267, 217, 105, 37, function()
        self.metric = "fixed_armor"
        self:DrawBoard()
    end)
    local columns = { -149, -62, 39, 142 }
    self.headers = {}
    for page, x in ipairs({ -212, 212 }) do
        self.headers[page] = { rule = add_rule(self.ranking, x, 115, 338, 3.5, 0.62) }
        for column, offset in ipairs(columns) do
            self.headers[page][column] = add_text(self.ranking, 18, x + offset, 133)
        end
    end
    self.rows = {}
    for index = 1, 10 do
        local x = index <= 5 and -212 or 212
        local y = 96 - ((index - 1) % 5) * 62
        self.rows[index] = {}
        if index % 5 ~= 0 then
            self.rows[index].rule = add_rule(self.ranking, x, y - 43, 304, 2.8, 0.48)
        end
        for column, offset in ipairs(columns) do
            self.rows[index][column] = add_text(self.ranking, 24, x + offset, y)
        end
        self.rows[index].credit_x, self.rows[index].credit_y = x - 162, y - 24
        self.rows[index][5] = add_text(self.ranking, 17, x, y - 24)
        self.rows[index][6] = add_text(self.ranking, 17, x, y - 24)
    end
    self.empty = add_text(self.ranking, 23, -212, -8)
    self.updated = add_text(self.ranking, 20, 192, -215)
    self:RefreshCatalog()
end)

function LedgerScreen:RefreshCatalog()
    self.ranking:Hide()
    self.catalog:Show()
    local visible = {}
    for _, entry in ipairs(self.entries) do
        if self.category == nil or entry.kind == self.category or entry.kind == "hybrid" then
            visible[#visible + 1] = entry
        end
    end
    local pages = math.max(1, math.ceil(#visible / slots_per_page))
    self.page = math.min(pages, math.max(1, self.page))
    self.page_number:SetString(string.format("%d / %d", self.page, pages))
    if self.page == 1 then
        self.previous:Disable()
    else
        self.previous:Enable()
    end
    if self.page == pages then
        self.next:Disable()
    else
        self.next:Enable()
    end
    for category, tab in pairs(self.tabs) do
        tab:SetTextures(atlas, self.category == category and "tab_active.tex" or "tab.tex", "tab_active.tex")
    end
    local focus = self.tiles[1]
    local buttons = { self.close, self.tabs.weapon, self.tabs.fixed_armor }
    for index, tile in ipairs(self.tiles) do
        local slot = visible[(self.page - 1) * slots_per_page + index]
        tile.entry = slot
        if slot then
            tile:SetHoverText(name(slot.prefab))
            show_icon(tile.icon, slot.prefab, 53)
            tile:Show()
            buttons[#buttons + 1] = tile
            if self.selection and slot.prefab == self.selection.prefab then
                focus = tile
            end
        else
            tile:Hide()
        end
    end
    LinkFocus(self, self.tiles[1].entry and focus or self.close, buttons)
    self.default_focus:SetFocus()
    self:RefreshBadges()
end

function LedgerScreen:RefreshBadges()
    for _, tile in ipairs(self.tiles) do
        if tile.entry and self.has_update(tile.entry.prefab) then
            tile.flash:Show()
        else
            tile.flash:Hide()
        end
    end
end

function LedgerScreen:OpenBoard(entry)
    self.selection = entry
    self.metric = (self.category == "fixed_armor" or entry.kind == "fixed_armor") and "fixed_armor" or "weapon"
    self.catalog:Hide()
    self.ranking:Show()
    self.title:SetString(name(entry.prefab))
    show_icon(self.equipment_icon, entry.prefab, 45)
    self:RefreshBoard()
    LinkFocus(self, self.back, { self.back, self.damage, self.defense, self.close })
    self.back:SetFocus()
end

function LedgerScreen:RefreshBoard()
    if not self.ranking.shown or self.selection == nil then
        return
    end
    self.day, self.results, self.waiting, self.unavailable = nil, {}, true, nil
    next_request = next_request % 2147483647 + 1
    self.request = next_request
    self:DrawBoard()
    local request = self.request
    self.send("browse", self.book, request, self.selection.prefab)
    self.inst:DoTaskInTime(4, function()
        if self.request == request and self.waiting then
            self.waiting = false
            self.unavailable = true
            self:DrawBoard()
        end
    end)
end

function LedgerScreen:Board(request, prefab, day, rows)
    if
        not self.ranking.shown
        or self.selection == nil
        or request ~= self.request
        or prefab ~= self.selection.prefab
    then
        return
    end
    self.waiting, self.unavailable, self.day, self.results = false, nil, day, rows
    self:DrawBoard()
    return true
end

function LedgerScreen:DrawBoard()
    local hybrid = self.selection.kind == "hybrid"
    if hybrid then
        self.damage:Show()
        self.defense:Show()
        self.damage:SetText(
            self.metric == "weapon" and text_for("● 伤害", "● Damage") or text_for("伤害", "Damage")
        )
        self.defense:SetText(
            self.metric == "fixed_armor" and text_for("● 防护", "● Armor") or text_for("防护", "Armor")
        )
    else
        self.damage:Hide()
        self.defense:Hide()
    end
    local headings = {
        text_for("名次", "Rank"),
        text_for("品质", "Quality"),
        text_for("强度", "Strength"),
        self.metric == "weapon" and text_for("伤害倍率", "Damage") or text_for("防护倍率", "Armor"),
    }
    for _, page in ipairs(self.headers) do
        show_rule(page.rule, #self.results > 0)
        for index, label in ipairs(page) do
            label:SetString(#self.results > 0 and headings[index] or "")
        end
    end
    for index, widgets in ipairs(self.rows) do
        local result = self.results[index]
        if widgets.rule then
            show_rule(widgets.rule, self.results[index + 1] ~= nil)
        end
        widgets[1]:SetString(result and tostring(index) or "")
        widgets[2]:SetString(result and Rules.QualityName(result.quality) or "")
        widgets[3]:SetString(result and tostring(result.strength) or "")
        widgets[4]:SetString(result and string.format("×%.2f", result.score) or "")
        local author, date = widgets[5], widgets[6]
        author:SetTruncatedString(
            result and (result.forger or text_for("锻造者不详", "Unknown forger")) or "",
            184,
            64,
            true
        )
        date:SetString(result and string.format(text_for("· 第 %d 天", "· Day %d"), result.day) or "")
        local author_width, date_width = author:GetRegionSize(), date:GetRegionSize()
        author:SetPosition(widgets.credit_x + author_width / 2, widgets.credit_y)
        date:SetPosition(widgets.credit_x + author_width + 5 + date_width / 2, widgets.credit_y)
        if result and result.mine then
            author:SetColour(0.48, 0.24, 0.07, 1)
        else
            author:SetColour(0.21, 0.14, 0.09, 1)
        end
        if result then
            local colour = Rules.qualities[result.quality].color
            widgets[2]:SetColour(colour[1] * 0.65, colour[2] * 0.53, colour[3] * 0.60, 1)
        end
    end
    local empty = self.waiting and text_for("正在查阅", "Opening the rankings")
        or self.unavailable and text_for("暂时无法查阅", "Rankings unavailable")
        or self.day == 0 and text_for("待首次公示", "Awaiting the first publication")
        or #self.results == 0 and text_for(
            "本世界暂无这件装备的榜单记录",
            "No published records for this equipment"
        )
        or ""
    self.empty:SetString(empty)
    self.updated:SetString(
        self.day and self.day > 0 and string.format(text_for("更新于第 %d 天", "Updated on day %d"), self.day)
            or ""
    )
end

function LedgerScreen:Close()
    TheFrontEnd:PopScreen(self)
end

function LedgerScreen:GetHelpText()
    if self.catalog.shown then
        return Paging.HelpText(self.previous, self.next)
    end
    return Paging.HelpText()
end

function LedgerScreen:OnControl(control, down)
    if LedgerScreen._base.OnControl(self, control, down) then
        return true
    end
    if self.catalog.shown and Paging.OnControl(control, down, self.previous, self.next) then
        return true
    end
    if not down and (control == CONTROL_CANCEL or control == CONTROL_PAUSE) then
        if self.catalog.shown then
            self:Close()
        else
            self:RefreshCatalog()
        end
        return true
    end
    return false
end

return LedgerScreen
