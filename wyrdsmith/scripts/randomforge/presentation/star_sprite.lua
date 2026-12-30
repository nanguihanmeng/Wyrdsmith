-- Local rendering primitives shared by the two constellation effects.
local M = {}

local BANK = "rf_constellation"
local PALETTE = {
    { 1, 0.70, 0.30 },
    { 0.34, 0.83, 1 },
    { 0.69, 0.45, 1 },
    { 1, 0.95, 0.76 },
}
-- The thread clip stores one still for each orientation in a half turn.
local THREAD_FRAMES = 32

function M.New(group, clip)
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false
    if group.kind ~= "ground" then
        inst.entity:AddFollower()
        inst.entity:SetParent(group.owner.entity)
    end

    local anim = inst.AnimState
    anim:SetBank(BANK)
    anim:SetBuild(BANK)
    anim:PlayAnimation(clip, true)
    anim:Pause()
    anim:SetLightOverride(1)
    if clip == "gem" then
        anim:SetBloomEffectHandle("shaders/anim.ksh")
    end
    return inst
end

function M.Resize(group, pool, clip, count)
    for i = #pool, count + 1, -1 do
        local inst = pool[i]
        if inst:IsValid() then
            inst:Remove()
        end
        pool[i] = nil
    end
    for i = #pool + 1, count do
        pool[i] = M.New(group, clip)
    end
end

function M.Follow(inst, group, x, y, depth, anchor)
    -- FollowSymbol's optional final argument selects a symbol instance.
    -- The layer is instead set on the follower's AnimState.
    inst.Follower:FollowSymbol(group.owner.GUID, anchor or group.anchor, x, y, 0, true)
    inst.AnimState:SetFinalOffset(depth >= 0 and 2 or -2)
end

function M.Star(inst, scale, alpha, hue, palette)
    palette = palette or PALETTE
    local first = math.floor(hue)
    local a, b = palette[first % #palette + 1], palette[(first + 1) % #palette + 1]
    local blend = hue - first
    local anim = inst.AnimState
    anim:SetScale(scale, scale, 1)
    anim:SetMultColour(a[1] + (b[1] - a[1]) * blend, a[2] + (b[2] - a[2]) * blend, a[3] + (b[3] - a[3]) * blend, alpha)
end

function M.Thread(inst, group, a, b, alpha)
    local dx, dy = b.x - a.x, b.y - a.y
    local frame = math.floor(math.atan2(dy, dx) * THREAD_FRAMES / math.pi + 0.5) % THREAD_FRAMES
    local scale = math.sqrt(dx * dx + dy * dy) / 32
    M.Follow(inst, group, (a.x + b.x) / 2, (a.y + b.y) / 2, a.depth + b.depth)
    local anim = inst.AnimState
    if frame ~= inst._rf_thread_frame then
        anim:SetFrame(frame)
        inst._rf_thread_frame = frame
    end
    anim:SetScale(scale, scale, 1)
    anim:SetMultColour(0.78, 0.89, 1, alpha)
end

return M
