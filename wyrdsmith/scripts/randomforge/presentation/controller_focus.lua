local axes = {
    { MOVE_LEFT, -1, 0 },
    { MOVE_RIGHT, 1, 0 },
    { MOVE_UP, 0, 1 },
    { MOVE_DOWN, 0, -1 },
}

return function(screen, preferred, candidates)
    local buttons, positions = {}, {}
    local focused, preferred_visible
    for _, button in ipairs(candidates) do
        button:ClearFocusDirs()
        if button.enabled and button:IsVisible() then
            buttons[#buttons + 1] = button
            positions[button] = button:GetPosition()
            focused = focused or button.focus
            preferred_visible = preferred_visible or button == preferred
        end
    end
    for _, button in ipairs(buttons) do
        local origin = positions[button]
        for _, axis in ipairs(axes) do
            local best, distance = nil, math.huge
            for _, other in ipairs(buttons) do
                local target = positions[other]
                local dx, dy = target.x - origin.x, target.y - origin.y
                local forward = dx * axis[2] + dy * axis[3]
                local across = dx * axis[3] - dy * axis[2]
                local cost = forward ^ 2 + 4 * across ^ 2
                if forward > 0 and cost < distance then
                    best, distance = other, cost
                end
            end
            button:SetFocusChangeDir(axis[1], best)
        end
    end
    screen.default_focus = preferred_visible and preferred or buttons[1]
    if screen.focus and screen.default_focus ~= nil and not focused and TheInput:ControllerAttached() then
        screen.default_focus:SetFocus()
    end
end
