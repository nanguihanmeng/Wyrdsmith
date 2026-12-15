local Rules = require("randomforge/equipment/borrowed_time_rules")
local clock_atlas = "images/rf_borrowed_time_clock.xml"
local clock_texture = "rf_borrowed_time_clock.tex"
local tick_sound = "dontstarve/HUD/WorldDeathTick"
local tick_channel = "rf_borrowed_time_tick"

local function create_clock(owner)
    local clock = CreateEntity("RFBorrowedTimeClock")
    clock.entity:AddTransform()
    clock.entity:AddImage()
    clock:AddTag("CLASSIFIED")
    clock:AddTag("NOCLICK")
    clock.persists = false
    clock.entity:SetParent(owner.entity)
    clock.Image:SetTexture(resolvefilepath(clock_atlas), clock_texture)
    clock.Image:SetSize(44, 44)
    clock.Image:Enable(true)
    return clock
end

return function(controls)
    local owner = controls.owner
    if owner.prefab ~= "wanda" then
        return
    end

    local clock
    local function remaining()
        local classified = owner.player_classified
        if classified == nil or classified.rf_borrowed_window == nil or owner:HasTag("playerghost") then
            return 0
        end
        return classified.rf_borrowed_window:value() * Rules.sync_interval
    end

    local function stop()
        if clock ~= nil then
            clock:Remove()
            clock = nil
            TheFrontEnd:GetSound():KillSound(tick_channel)
        end
    end

    local function tick()
        local time_left = remaining()
        if time_left <= 0 then
            stop()
            return
        end
        local rider = owner.replica.rider
        clock.Image:SetWorldOffset(0, rider ~= nil and rider:IsRiding() and 4.2 or 3.1, 0)
        local sound = TheFrontEnd:GetSound()
        sound:KillSound(tick_channel)
        sound:PlaySound(tick_sound, tick_channel, 0.8)
        clock:DoTaskInTime(0.18 + 0.09 * time_left, tick)
    end

    local function refresh()
        if remaining() <= 0 then
            stop()
        elseif clock == nil then
            clock = create_clock(owner)
            tick()
        end
    end

    controls.inst:ListenForEvent("rf_borrowed_time_windowdirty", refresh, owner)
    controls.inst:ListenForEvent("onremove", stop)
    controls.inst:DoTaskInTime(0, refresh)
end
