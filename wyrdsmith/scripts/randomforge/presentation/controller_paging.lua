local TextFor = require("randomforge/language").Text

local M = {}

function M.OnControl(control, down, previous, next_page)
    if not TheInput:ControllerAttached() then
        return false
    end
    local button = control == CONTROL_SCROLLBACK and previous or control == CONTROL_SCROLLFWD and next_page
    if not button then
        return false
    end
    if not down and button.enabled then
        TheFrontEnd:GetSound():PlaySound("dontstarve/HUD/click_move")
        button.onclick()
    end
    return true
end

function M.HelpText(previous, next_page)
    if not TheInput:ControllerAttached() then
        return ""
    end
    local id = TheInput:GetControllerID()
    local function hint(control, label)
        return TheInput:GetLocalizedControl(id, control) .. " " .. label
    end
    local labels = { hint(CONTROL_CANCEL, STRINGS.UI.HELP.BACK) }
    if previous ~= nil and previous.enabled then
        labels[#labels + 1] = hint(CONTROL_SCROLLBACK, TextFor("上一页", "Previous page"))
    end
    if next_page ~= nil and next_page.enabled then
        labels[#labels + 1] = hint(CONTROL_SCROLLFWD, TextFor("下一页", "Next page"))
    end
    return table.concat(labels, "  ")
end

return M
