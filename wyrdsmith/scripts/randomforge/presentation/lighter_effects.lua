local M = {}
local modes = {
    normal = { "firesplash_fx", "dontstarve/common/fireAddFuel", 0.55 },
    lunar = { "moonpulse2_fx", "moonstorm/common/moonstorm/spark_attack", 0.6 },
    shadow = { "shadowstrike_slash2_fx", "meta4/shadow_snap/snap", 0.8 },
}

function M.Hit(mode, point)
    local profile = modes[mode]
    local fx = SpawnPrefab(profile[1])
    if fx ~= nil then
        fx.Transform:SetPosition(point:Get())
        fx.Transform:SetScale(profile[3], profile[3], profile[3])
    end
    local sound = SpawnPrefab("rf_lighter_impact_sound")
    if sound ~= nil then
        sound.Transform:SetPosition(point:Get())
        sound.SoundEmitter:PlaySound(profile[2])
    end
end

function M.Splash(point)
    local fx = SpawnPrefab("moonpulse_fx")
    if fx ~= nil then
        fx.Transform:SetPosition(point:Get())
        fx.Transform:SetScale(0.42, 0.42, 0.42)
    end
end

return M
