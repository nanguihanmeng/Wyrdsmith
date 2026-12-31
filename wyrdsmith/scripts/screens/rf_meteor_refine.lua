local Screen = require("widgets/screen")
local Image = require("widgets/image")
local Text = require("widgets/text")
local Widget = require("widgets/widget")
local Templates = require("widgets/redux/templates")
local Rules = require("randomforge/equipment/quality_rules")
local State = require("randomforge/equipment/identity_state")
local LighterState = require("randomforge/equipment/lighter_state")
local Refine = require("randomforge/refinement/slot_rules")
local DisplayState = require("randomforge/presentation/display_state")
local Language = require("randomforge/language")
local LinkFocus = require("randomforge/presentation/controller_focus")
local Paging = require("randomforge/presentation/controller_paging")
local Catalog = require("randomforge/meteors/catalog")
local QualityText = require("randomforge/presentation/quality_text")

local PAGE_SIZE = 12
local ScreenClass = Class(Screen, function(self, player, station, submit, craft)
    Screen._ctor(self, "RFMeteorRefine")
    self.player, self.station, self.submit, self.craft = player, station, submit, craft
    self.active_slot = 1
    self.mode, self.page = "equipment", 1
    self:AddChild(Templates.BackgroundTint())
    local root = self:AddChild(Templates.ScreenRoot())
    self.dialog = root:AddChild(Templates.CurlyWindow(905, 545, "陨石精炼"))

    local function slot(x, label, on_click)
        local button = self.dialog:AddChild(Templates.StandardButton(on_click, nil, { 110, 88 }))
        button:SetPosition(x, 122)
        button.picture = button:AddChild(Image())
        button.picture:SetSize(55, 55)
        button.picture:SetClickable(false)
        local caption = self.dialog:AddChild(Text(CHATFONT, 27, label))
        caption:SetPosition(x, 174)
        return button
    end

    self.equipment = slot(-315, "装备", function()
        self:Choose("equipment")
    end)
    self.mineral = slot(-110, "矿石或晶体", function()
        self:Choose("ore")
    end)
    self.preview = slot(95, "精炼预览", function() end)
    self.preview:Disable()
    self.hammer = self.dialog:AddChild(
        Templates.IconButton(GetInventoryItemAtlas("hammer.tex"), "hammer.tex", "精炼", false, true, function()
            self:Hammer()
        end)
    )
    self.hammer:SetPosition(295, 126)

    self.mineral_grade = self.dialog:AddChild(QualityText())
    self.mineral_grade:SetPosition(-110, 210)
    self.mineral_grade:Hide()

    self.description = self.dialog:AddChild(Text(CHATFONT, 26))
    self.description:SetPosition(0, 60)
    self.items = self.dialog:AddChild(Widget("items"))
    self.refine_slots = {}
    for index = 1, 3 do
        local button = self.dialog:AddChild(Templates.StandardButton(function()
            if self.pending then
                return
            end
            self.active_slot, self.feedback = index, nil
            self:Refresh()
        end, "", { 180, 36 }))
        button:SetPosition((index - 2) * 195, -132)
        self.refine_slots[index] = button
    end
    self.craft_buttons = {}
    for index = 2, 3 do
        local button = self.dialog:AddChild(Templates.StandardButton(function()
            self:CraftCrystal(index)
        end, Refine.recipes[index][4], { 260, 38 }))
        button:SetPosition(index == 2 and -160 or 160, -230)
        self.craft_buttons[index] = button
    end
    self.previous = self.dialog:AddChild(Templates.StandardButton(function()
        self.page = self.page - 1
        self:Refresh()
    end, "上一页", { 128, 48 }))
    self.previous:SetPosition(-172, -180)
    self.next = self.dialog:AddChild(Templates.StandardButton(function()
        self.page = self.page + 1
        self:Refresh()
    end, "下一页", { 128, 48 }))
    self.next:SetPosition(0, -180)
    self.close = self.dialog:AddChild(Templates.StandardButton(function()
        self:Close()
    end, "关闭", { 128, 48 }))
    self.close:SetPosition(172, -180)
    self.default_focus = self.equipment
    self.refresh_inventory = function()
        if not self.pending then
            self:Refresh()
        end
    end
    for _, event in ipairs({ "itemget", "itemlose", "equip", "unequip" }) do
        self.inst:ListenForEvent(event, self.refresh_inventory, player)
    end
    self:Refresh()
end)

local function ShowItem(image, item)
    local replica = item ~= nil and item:IsValid() and item.replica.inventoryitem or nil
    if replica == nil then
        image:Hide()
        return
    end
    image:SetTexture(replica:GetAtlas(), replica:GetImage())
    image:SetSize(55, 55)
    image:Show()
end

local function can_choose(item, mode)
    if item == nil or not item:IsValid() then
        return false
    end
    if mode == "ore" then
        return Refine.ForOre(item.prefab) ~= nil or Refine.CrystalSlot(item.prefab) ~= nil
    end
    return Rules.Adapter(item.prefab) ~= nil and not item:HasTag("broken") and State.Read(item) ~= nil
end

function ScreenClass:Choose(mode)
    if self.pending then
        return
    end
    self.mode, self.page, self.feedback = mode, 1, nil
    self:Refresh()
end

function ScreenClass:SelectedCode()
    local equipment, ore = self.selected_equipment, self.selected_ore
    if not can_choose(equipment, "equipment") or ore == nil or not ore:IsValid() then
        return
    end
    local code = Refine.ForOre(ore.prefab)
    local count = State.ReadRefineSlots(equipment)
    local unlock = Refine.CrystalSlot(ore.prefab)
    if unlock ~= nil then
        if unlock == count + 1 then
            return -unlock, count
        end
        return
    end
    if self.active_slot > count then
        return
    end
    local old = State.ReadRefine(equipment, self.active_slot)
    local profile = Refine.Get(code)
    local melee_only = profile ~= nil and (profile.ratio ~= nil or profile.damage_bonus ~= nil)
    if
        profile ~= nil
        and (not melee_only or equipment.prefab == "lighter" or not equipment:HasAnyTag(
            "projectile",
            "rangedweapon",
            "pseudorangedweapon"
        ))
        and (profile.effect == nil or not profile.effect.waterproof or equipment:HasTag("waterproofer"))
        and Refine.CanRefine(Rules.Adapter(equipment.prefab), old, code)
    then
        for index = 1, count do
            local other = Refine.Get(State.ReadRefine(equipment, index))
            if index ~= self.active_slot and other ~= nil and other.family == profile.family then
                return
            end
        end
        return code, old
    end
end

function ScreenClass:ChooseItem(item)
    if self.pending or not can_choose(item, self.mode) then
        return
    end
    self.finished, self.feedback = nil, nil
    if self.mode == "equipment" then
        self.selected_equipment = item
        self.active_slot = 1
        self.mode, self.page = "ore", 1
    else
        self.selected_ore = item
    end
    self:Refresh()
end

function ScreenClass:DescribePreview(code, old)
    if code < 0 then
        return "开启第 " .. -code .. " 槽 · 新槽为空"
    end
    local message = Refine.Describe(code)
    local equipment = self.selected_equipment
    local profile = Refine.Get(code)
    if equipment.prefab == "lighter" then
        local willow_only = self.player.prefab ~= "willow"
        local melee_only = profile.damage_bonus ~= nil or profile.ratio ~= nil
        if willow_only then
            return message .. Language.Text(" · 薇洛持用时生效", " · Applies when wielded by Willow")
        elseif melee_only then
            message = message .. Language.Text(" · 近战形态生效", " · Melee form only")
            if LighterState.Mode(self.player) == "lunar" then
                return message
            end
        end
    end
    if not self.numeric_preview or profile.ratio ~= nil then
        return message
    end
    DisplayState.Request(self.selected_equipment)
    local sample = DisplayState.Get(self.selected_equipment)
    if
        sample == nil
        or sample.refine ~= State.ReadRefine(self.selected_equipment, 1)
        or (sample.refine2 or 0) ~= State.ReadRefine(self.selected_equipment, 2)
        or (sample.refine3 or 0) ~= State.ReadRefine(self.selected_equipment, 3)
    then
        return message
    end
    local channel, bonus = Refine.PlanarBonus(code)
    if channel ~= nil then
        local is_damage = channel == "planardamage"
        local before = is_damage and (sample.planar_damage or 0) or (sample.planar or 0)
        local _, old_bonus = Refine.PlanarBonus(old)
        local q, s = State.Read(self.selected_equipment)
        local factor = Rules.PlanarMultiplier(q, s)
        local unscaled = is_damage and 0 or sample.unscaled_defense
        local after = before + (bonus - (old_bonus or 0)) * factor + unscaled * (factor - 1)
        local label = is_damage and "位面伤害" or "位面防护"
        return string.format("%s · %.2f → %.2f", label, before, after)
    end
    if sample.damage == nil then
        return message
    end
    local next_damage = sample.damage / Refine.DamageMultiplier(old) * Refine.DamageMultiplier(code)
    return string.format("%s · %.2f → %.2f", message, sample.damage, next_damage)
end

function ScreenClass:OnUpdate()
    if self.numeric_preview then
        local code, old = self:SelectedCode()
        if code ~= nil then
            local message = self:DescribePreview(code, old)
            if self.description:GetString() ~= message then
                self.description:SetString(message)
            end
        end
    end
    return true
end

function ScreenClass:Refresh()
    self.items:KillAllChildren()
    local equipment, ore = self.selected_equipment, self.selected_ore
    local code, old = self:SelectedCode()
    local profile = Refine.Get(code)
    self.numeric_preview = self.feedback == nil
        and profile ~= nil
        and (profile.damage_bonus ~= nil or profile.planar ~= nil)
    local tier = ore ~= nil and ore:IsValid() and Catalog.OreTier(ore.prefab) or nil
    if tier ~= nil then
        self.mineral_grade:SetContent("「" .. Catalog.OreGrade(tier) .. "」", tier, CHATFONT, 20, nil, true)
        self.mineral_grade:Show()
    else
        self.mineral_grade:SetContent("", nil, CHATFONT, 20)
        self.mineral_grade:Hide()
    end
    ShowItem(self.equipment.picture, equipment)
    ShowItem(self.mineral.picture, ore)
    ShowItem(self.preview.picture, code ~= nil and equipment or self.finished)
    local count = State.ReadRefineSlots(equipment)
    for index, button in ipairs(self.refine_slots) do
        local mineral = Refine.Get(State.ReadRefine(equipment, index))
        local status = index > count and "未开启" or mineral ~= nil and mineral.name or "空槽"
        button:SetText((self.active_slot == index and "● " or "") .. index .. " · " .. status)
        if equipment ~= nil and index <= count and not self.pending then
            button:Enable()
        else
            button:Disable()
        end
    end
    for _, button in pairs(self.craft_buttons) do
        if self.pending or self.craft == nil then
            button:Disable()
        else
            button:Enable()
        end
    end
    if code ~= nil and not self.pending then
        self.hammer:Enable()
    else
        self.hammer:Disable()
    end
    local message = self.feedback
    if message == nil then
        if code ~= nil then
            message = self:DescribePreview(code, old)
        elseif equipment ~= nil and ore ~= nil then
            message = "请选择已开启槽位和适用矿石，或使用对应的开槽晶体。"
        else
            message = self.mode == "equipment" and "选择一件已锻造的武器或防具"
                or "选择矿石或开槽晶体"
        end
    end
    self.description:SetString(message)

    local inventory = self.player.replica.inventory
    local choices, seen = {}, {}
    local function collect(items)
        for _, item in pairs(items) do
            if not seen[item] and can_choose(item, self.mode) then
                choices[#choices + 1], seen[item] = item, true
            end
        end
    end
    local overflow = inventory ~= nil and inventory:GetOverflowContainer() or nil
    if inventory ~= nil then
        collect(inventory:GetItems())
        collect(inventory:GetEquips())
    end
    if overflow ~= nil and not overflow:IsReadOnlyContainer() then
        collect(overflow:GetItems())
    end
    local backpack = overflow ~= nil and overflow.inst or nil
    if backpack ~= self.backpack then
        for _, event in ipairs({ "itemget", "itemlose" }) do
            if self.backpack ~= nil then
                self.inst:RemoveEventCallback(event, self.refresh_inventory, self.backpack)
            end
            if backpack ~= nil then
                self.inst:ListenForEvent(event, self.refresh_inventory, backpack)
            end
        end
        self.backpack = backpack
    end
    table.sort(choices, function(a, b)
        return a.prefab == b.prefab and a.GUID < b.GUID or a.prefab < b.prefab
    end)
    local last_page = math.max(1, math.ceil(#choices / PAGE_SIZE))
    self.page = math.clamp(self.page, 1, last_page)
    if self.page > 1 then
        self.previous:Enable()
    else
        self.previous:Disable()
    end
    if self.page < last_page then
        self.next:Enable()
    else
        self.next:Disable()
    end
    local buttons = {
        self.equipment,
        self.mineral,
        self.hammer,
        self.refine_slots[1],
        self.refine_slots[2],
        self.refine_slots[3],
        self.close,
        self.craft_buttons[2],
        self.craft_buttons[3],
    }
    local first_choice
    for index = 1, PAGE_SIZE do
        local item = choices[(self.page - 1) * PAGE_SIZE + index]
        if item == nil then
            break
        end
        local button = self.items:AddChild(Templates.StandardButton(function()
            self:ChooseItem(item)
        end, nil, { 125, 65 }))
        button:SetPosition(-355 + ((index - 1) % 6) * 142, 0 - math.floor((index - 1) / 6) * 78)
        button:SetHoverText(item:GetDisplayName())
        first_choice = first_choice or button
        buttons[#buttons + 1] = button
        local image = button:AddChild(Image())
        image:SetPosition(-32, 0)
        image:SetClickable(false)
        ShowItem(image, item)
        local label = button:AddChild(Text(CHATFONT, 20, item:GetDisplayName()))
        label:SetPosition(23, 0)
        label:SetRegionSize(66, 54)
        label:EnableWordWrap(true)
        label:SetClickable(false)
    end
    LinkFocus(self, first_choice or self.equipment, buttons)
end

function ScreenClass:Hammer()
    local code, old = self:SelectedCode()
    if self.pending or code == nil or not self.station:IsValid() then
        return
    end
    self.pending = code < 0 and "unlock" or "refine"
    self.feedback = "正在精炼…"
    self:Refresh()
    self.submit(self, self.station, self.selected_equipment, self.selected_ore, old, self.active_slot)
end

function ScreenClass:CraftCrystal(index)
    if self.pending or self.craft == nil or not self.station:IsValid() then
        return
    end
    self.pending, self.feedback = "craft", "正在制作开槽晶体…"
    self:Refresh()
    self.craft(self, self.station, index)
end

function ScreenClass:WaitFor(id)
    self.request_id = id
    self.request_timeout = self.inst:DoTaskInTime(8, function()
        self.request_timeout = nil
        self.request_id, self.pending = nil, nil
        self.feedback = "尚未收到结果，请先检查装备和材料再提交。"
        self:Refresh()
    end)
end

function ScreenClass:Result(id, ok)
    if self.pending == nil or self.request_id ~= id then
        return
    end
    self.request_timeout:Cancel()
    self.request_timeout, self.request_id = nil, nil
    local operation = self.pending
    self.pending = nil
    if ok and operation ~= "craft" then
        self.finished = self.selected_equipment
        self.selected_equipment, self.selected_ore = nil, nil
        self.mode, self.page = "equipment", 1
        self.active_slot = 1
    end
    if operation == "craft" then
        self.feedback = ok and "开槽晶体制作完成。"
            or "制作失败，请检查矿石数量和暗影操控器距离。"
    elseif operation == "unlock" then
        self.feedback = ok and "新槽位已开启。"
            or "开槽失败，请检查晶体顺序和暗影操控器距离。"
    else
        self.feedback = ok and "精炼完成，装备已返回原处。"
            or "精炼失败，请检查装备、矿石和暗影操控器距离。"
    end
    self:Refresh()
end

function ScreenClass:Close()
    TheFrontEnd:PopScreen(self)
end

function ScreenClass:GetHelpText()
    if not self.pending then
        return Paging.HelpText(self.previous, self.next)
    end
    return Paging.HelpText()
end

function ScreenClass:OnControl(control, down)
    if ScreenClass._base.OnControl(self, control, down) then
        return true
    end
    if not self.pending and Paging.OnControl(control, down, self.previous, self.next) then
        return true
    end
    if not down and control == CONTROL_CANCEL then
        self:Close()
        return true
    end
end

return ScreenClass
