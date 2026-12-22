local Screen = require("widgets/screen")
local Text = require("widgets/text")
local Image = require("widgets/image")
local Templates = require("widgets/redux/templates")
local Survey = require("randomforge/meteors/survey")
local Map = require("randomforge/presentation/meteor_survey_map")
local TextFor = require("randomforge/language").Text
local LinkFocus = require("randomforge/presentation/controller_focus")
local Paging = require("randomforge/presentation/controller_paging")

local function display_eye(image, eye)
    local inventoryitem = eye ~= nil and eye:IsValid() and eye.replica.inventoryitem or nil
    if inventoryitem == nil then
        image:Hide()
        return
    end
    image:SetTexture(inventoryitem:GetAtlas(), inventoryitem:GetImage())
    image:SetSize(49, 49)
    image:Show()
end

local SurveyScreen = Class(Screen, function(self, player, submit)
    Screen._ctor(self, "RFMeteorSurvey")
    self.player, self.submit = player, submit
    self:AddChild(Templates.BackgroundTint())
    local root = self:AddChild(Templates.ScreenRoot())
    self.window = root:AddChild(Templates.CurlyWindow(660, 490, TextFor("陨石观测", "Meteor Survey")))

    self.feedback = self.window:AddChild(Text(CHATFONT, 24))
    self.feedback:SetPosition(0, 174)
    self.choices = {}
    for index = 1, 6 do
        local button = self.window:AddChild(Templates.StandardButton(function()
            if self.pending == nil then
                self.selected = self.choices[index].eye
                self.message = nil
                self:RefreshPayment()
            end
        end, nil, { 78, 68 }))
        button:SetPosition((index - 3.5) * 86, 105)
        button.picture = button:AddChild(Image())
        button.picture:SetClickable(false)
        self.choices[index] = button
    end
    self.slot = self.window:AddChild(Templates.StandardButton(function()
        if self.pending == nil then
            self.selected = nil
            self:RefreshPayment()
        end
    end, nil, { 76, 66 }))
    self.slot:SetPosition(-127, 20)
    self.slot.picture = self.slot:AddChild(Image())
    self.slot.picture:SetClickable(false)
    self.pay = self.window:AddChild(Templates.StandardButton(function()
        if self.can_retry or (self.pending == nil and self.selected ~= nil and self.selected:IsValid()) then
            self.submit(self, self.selected)
        end
    end, TextFor("交付月眼并观测", "Offer Moonlens"), { 216, 58 }))
    self.pay:SetPosition(49, 20)
    self.rows = self.window:AddChild(Text(CHATFONT, 23))
    self.rows:SetPosition(0, -95)
    self.rows:SetHAlign(ANCHOR_LEFT)
    self.open_map = self.window:AddChild(Templates.StandardButton(function()
        local result = Map.Get()
        if Map.IsLocal(result) and #result.rows > 0 then
            local controls = self.player.HUD and self.player.HUD.controls
            if controls ~= nil then
                TheFrontEnd:PopScreen(self)
                local row = result.rows[1]
                controls:ShowMap(Vector3(row.x, 0, row.z))
            end
        end
    end, TextFor("在地图上查看", "View on Map"), { 200, 50 }))
    self.open_map:SetPosition(-120, -198)
    self.close = self.window:AddChild(Templates.StandardButton(function()
        self:Close()
    end, TextFor("关闭", "Close"), { 140, 50 }))
    self.close:SetPosition(140, -198)
    local function refresh()
        self:RefreshEyes()
    end
    for _, event in ipairs({ "itemget", "itemlose", "newactiveitem", "equip", "unequip" }) do
        self.inst:ListenForEvent(event, refresh, player)
    end
    self:RefreshEyes()
    self:ShowResults(Map.Get(), true)
end)

function SurveyScreen:RefreshFocus()
    local buttons = { self.slot, self.pay, self.open_map, self.close }
    for _, choice in ipairs(self.choices) do
        buttons[#buttons + 1] = choice
    end
    LinkFocus(self, self.choices[1].eye and self.choices[1] or self.close, buttons)
end

function SurveyScreen:RefreshEyes()
    local inventory = self.player.replica.inventory
    local overflow = inventory and inventory:GetOverflowContainer()
    local seen, available = {}, {}
    local selected_owned = false
    local function collect(items)
        for _, eye in pairs(items or {}) do
            if eye:IsValid() and Survey.IsEye(eye) then
                selected_owned = selected_owned or eye == self.selected
                if not seen[eye.prefab] then
                    seen[eye.prefab] = true
                    available[#available + 1] = eye
                end
            end
        end
    end
    if inventory ~= nil then
        collect(inventory:GetItems())
        local active = inventory:GetActiveItem()
        if active ~= nil then
            collect({ active })
        end
    end
    if overflow ~= nil then
        collect(overflow:GetItems())
    end
    if not selected_owned then
        self.selected = nil
    end
    table.sort(available, function(a, b)
        return a.prefab < b.prefab
    end)
    for index, button in ipairs(self.choices) do
        local eye = available[index]
        button.eye = eye
        if eye ~= nil then
            display_eye(button.picture, eye)
            button:SetHoverText(eye:GetDisplayName())
            button:Show()
        else
            button:Hide()
        end
    end
    self:RefreshPayment()
end

function SurveyScreen:RefreshPayment()
    display_eye(self.slot.picture, self.selected)
    self.pay:SetText(
        self.can_retry and TextFor("重新接收观测结果", "Retry Survey")
            or TextFor("交付月眼并观测", "Offer Moonlens")
    )
    if self.pending ~= nil and not self.can_retry then
        self.feedback:SetString(TextFor("正在观测……", "Surveying…"))
        self.close:Disable()
        self.open_map:Disable()
    else
        self.close:Enable()
        self.open_map:Enable()
        self.feedback:SetString(
            self.message
                or TextFor("每次观测消耗一枚已镶宝石的月眼", "Each survey costs one socketed Moonlens")
        )
    end
    if self.can_retry or (self.pending == nil and self.selected ~= nil) then
        self.pay:Enable()
    else
        self.pay:Disable()
    end
    self:RefreshFocus()
end

function SurveyScreen:ShowResults(result, show_previous)
    local rows = {}
    self.open_map:Hide()
    if result ~= nil then
        for index, row in ipairs(result.rows) do
            rows[index] = string.format("%d. %s  (%.1f, %.1f)", index, Survey.LocationName(result, row), row.x, row.z)
        end
        if #rows == 0 then
            rows[1] = TextFor("本次观测未发现可开采的陨石", "No unmined meteors found.")
        elseif Map.IsLocal(result) then
            self.open_map:Show()
        end
        if show_previous then
            table.insert(rows, 1, TextFor("上次观测", "Previous Survey"))
        end
    end
    self.rows:SetString(table.concat(rows, "\n"))
    self:RefreshFocus()
end

function SurveyScreen:WaitFor(id, can_retry)
    self.pending = id
    self.can_retry = can_retry
    self.message = can_retry
            and TextFor(
                "结果尚未收到，重试不会重复扣除月眼",
                "No result yet. Retrying will not consume another Moonlens."
            )
        or nil
    self:RefreshPayment()
    if not can_retry then
        self.timeout_task = self.inst:DoTaskInTime(8, function()
            self.timeout_task = nil
            self:WaitFor(id, true)
        end)
    end
end

function SurveyScreen:Result(id, status, data)
    if self.pending ~= id then
        return
    end
    self.pending = nil
    self.can_retry = nil
    if self.timeout_task ~= nil then
        self.timeout_task:Cancel()
        self.timeout_task = nil
    end
    if status == "ok" then
        self.selected = nil
        self.message = TextFor("已交付一枚月眼", "One Moonlens offered")
        self:ShowResults(data)
    elseif status == "unavailable" then
        self.message = TextFor("暂时无法观测", "Survey unavailable")
    else
        self.message = TextFor("请靠近月晷并选一枚月眼", "Approach the Moon Dial and select a Moonlens")
    end
    self:RefreshEyes()
end

function SurveyScreen:Close()
    if self.pending == nil or self.can_retry then
        TheFrontEnd:PopScreen(self)
    end
end

function SurveyScreen:GetHelpText()
    return Paging.HelpText()
end

function SurveyScreen:OnControl(control, down)
    if SurveyScreen._base.OnControl(self, control, down) then
        return true
    end
    if not down and control == CONTROL_CANCEL then
        self:Close()
        return true
    end
end

return SurveyScreen
