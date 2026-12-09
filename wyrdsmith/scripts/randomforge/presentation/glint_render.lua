-- D82/D83: client-local ultimate appearance.
--
-- Ownership, slot and profile travel once on a small server carrier; every
-- moving point is a non-networked local entity. There is no per-frame network
-- traffic, no Light, no sound, no RNG and no saved state in this module.
--
-- Two coordinate paths are kept separate:
--   * worn/held FX are independent Followers. Their offsets are symbol-local
--     and are passed to FollowSymbol. They are never put through
--     Transform:SetPosition, because that API is world-space.
--   * ground FX are unparented local entities positioned in world units around
--     the item transform.
--
-- FollowSymbol's 8th argument is a symbol instance index (native
-- armor_lunarplant.lua:348 / armor_voidcloth.lua:203 pass i-1), not a draw
-- layer. We omit it and use AnimState:SetFinalOffset for draw order.
--
-- The armour layer is a local additive glint band along the native swap symbol.
-- It does NOT recolour the character and it is NOT a pixel-accurate skin mask.

local Motion = require("randomforge/presentation/fx_motion")
local Profiles = require("randomforge/presentation/fx_profiles")
local State = require("randomforge/equipment/identity_state")

local M = {
    version = "ultimate-visual-2.0",
    active_limit = 8,
    ground_limit = 3,
    max_distance_sq = Profiles.max_distance_sq,
    groups = {},
    ticker = nil,
    ground_items = setmetatable({}, { __mode = "k" }),
}

local FRAME = FRAMES or (1 / 30)
local HELD_ORB_SCALE = 0.82

local function client_render()
    return TheNet == nil or not TheNet:IsDedicated()
end

local function valid(inst)
    return inst ~= nil and type(inst.IsValid) == "function" and inst:IsValid()
end

local function local_entity()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false
    return inst
end

local function add_anim(inst, bank, build, anim)
    inst.entity:AddAnimState()
    inst.AnimState:SetBank(bank)
    inst.AnimState:SetBuild(build)
    inst.AnimState:PlayAnimation(anim, true)
    inst.AnimState:SetFinalOffset(1)
    return inst
end

local function destroy(inst)
    if inst ~= nil and inst:IsValid() then
        inst:Remove()
    end
end

-- Every worn point owns its Follower. No symbol-instance index is passed, so
-- index 0 (the normal displayed instance) is used. Offsets stay in the same
-- symbol-local unit as the profile.
local function follow_entity(owner, anchor, x, y)
    local inst = local_entity()
    inst.entity:AddFollower()
    inst.entity:SetParent(owner.entity)
    inst.Follower:FollowSymbol(owner.GUID, anchor, x or 0, y or 0, 0, true)
    return inst
end

local function set_follow(inst, owner, anchor, x, y)
    inst.Follower:FollowSymbol(owner.GUID, anchor, x, y, 0, true)
end

local function make_orb(owner, anchor, scale, alpha)
    local orb = follow_entity(owner, anchor, 0, 0)
    add_anim(orb, "wortox_soul_ball", "wortox_soul_ball", "idle_loop")
    orb.AnimState:SetFinalOffset(2)
    orb.AnimState:SetMultColour(1, 0.68, 0.10, alpha or 0.56)
    -- The native soul texture is red, so a stronger gold additive tint is
    -- required to make the held result read as gold instead of crimson.
    orb.AnimState:SetAddColour(0.46, 0.33, 0.03, 0)
    orb.AnimState:SetLightOverride(0.38)
    orb.AnimState:SetScale(scale * HELD_ORB_SCALE, scale * HELD_ORB_SCALE, 1)
    return orb
end

local function make_tail(owner, anchor, scale)
    local tail = follow_entity(owner, anchor, 0, 0)
    add_anim(tail, "carnival_sparkle", "carnival_sparkle", "sparkle")
    tail.AnimState:SetMultColour(1, 0.86, 0.55, 0)
    tail.AnimState:SetLightOverride(0.55)
    tail.AnimState:SetScale(scale, scale, 1)
    tail:Hide()
    return tail
end

local function make_point(owner, anchor, scale)
    local point = follow_entity(owner, anchor, 0, 0)
    add_anim(point, "carnival_sparkle", "carnival_sparkle", "sparkle")
    point.AnimState:SetMultColour(1, 0.88, 0.58, 0)
    point.AnimState:SetLightOverride(0.55)
    point.Transform:SetScale(scale * 0.55, scale * 2.2, 1)
    point:Hide()
    return point
end

-- Ground points are unparented world-space entities. They deliberately do not
-- have a Follower, so no symbol-pixel offset can leak into their transform.
local function make_world_orb(scale)
    local orb = local_entity()
    add_anim(orb, "wortox_soul_ball", "wortox_soul_ball", "idle_loop")
    orb.AnimState:SetFinalOffset(2)
    orb.AnimState:SetMultColour(1, 0.84, 0.42, 0.42)
    orb.AnimState:SetAddColour(0.20, 0.13, 0.02, 0)
    orb.AnimState:SetLightOverride(0.45)
    orb.AnimState:SetScale(scale, scale, 1)
    return orb
end

local function make_world_tail(scale)
    local tail = local_entity()
    add_anim(tail, "carnival_sparkle", "carnival_sparkle", "sparkle")
    tail.AnimState:SetMultColour(1, 0.86, 0.55, 0)
    tail.AnimState:SetLightOverride(0.55)
    tail.AnimState:SetScale(scale, scale, 1)
    tail:Hide()
    return tail
end

local function make_world_point(scale)
    local point = local_entity()
    add_anim(point, "carnival_sparkle", "carnival_sparkle", "sparkle")
    point.AnimState:SetMultColour(1, 0.88, 0.58, 0)
    point.AnimState:SetLightOverride(0.55)
    point.Transform:SetScale(scale * 0.55, scale * 2.2, 1)
    point:Hide()
    return point
end

local function is_broken(item)
    if item:HasTag("broken") then
        return true
    end
    local anim = item.AnimState
    return anim ~= nil and type(anim.IsCurrentAnimation) == "function" and anim:IsCurrentAnimation("broken")
end

function M.IsQualifiedItem(item)
    if item == nil or not valid(item) then
        return false
    end
    local q, s = State.Read(item)
    if q ~= 8 or s ~= 10 then
        return false
    end
    if is_broken(item) then
        return false
    end
    local inv = item.replica and item.replica.inventoryitem
    if inv ~= nil and type(inv.IsHeld) == "function" and inv:IsHeld() then
        return false
    end
    if type(item.IsInLimbo) == "function" and item:IsInLimbo() then
        return false
    end
    return true
end

local function owner_visible(owner)
    return valid(owner) and not owner:HasTag("playerghost") and owner.entity ~= nil and owner.entity:IsVisible()
end

local function distance_to_player(inst)
    local player = rawget(_G, "ThePlayer") or ThePlayer
    if player == nil or not valid(player) then
        return 0
    end
    if inst == player then
        return 0
    end
    if type(inst.GetDistanceSqToInst) ~= "function" then
        return 0
    end
    return inst:GetDistanceSqToInst(player)
end

function M.GroupVisible(g)
    if g.kind == "ground" then
        local item = g.item
        if not valid(item) or is_broken(item) then
            return false
        end
        if type(item.IsInLimbo) == "function" and item:IsInLimbo() then
            return false
        end
        local inv = item.replica and item.replica.inventoryitem
        if inv ~= nil and type(inv.IsHeld) == "function" and inv:IsHeld() then
            return false
        end
        if item.entity == nil or not item.entity:IsVisible() then
            return false
        end
        return distance_to_player(item) <= M.max_distance_sq
    end
    if not owner_visible(g.owner) then
        return false
    end
    return distance_to_player(g.owner) <= M.max_distance_sq
end

local function trail_limit(g, density)
    local base = g.profile.trail_count or Profiles.trail_pool
    if density ~= nil and density < 1 then
        return math.min(2, base)
    end
    return base
end

local function point_limit(g, density)
    local base = g.profile.points or 6
    if density ~= nil and density < 1 then
        return math.min(4, base)
    end
    return base
end

local function weapon_tick(g)
    if not M.GroupVisible(g) then
        M.Suspend(g)
        M.RefreshBudget()
        return
    end
    local now = GetTime()
    local p = g.profile
    local x, y = Motion.WeaponOffset(now, p, g.phase)
    set_follow(g.orb, g.owner, g.anchor, x, y)
    local pulse = 0.46 + 0.12 * math.sin(now * 1.35 + (g.phase % 17))
    g.orb.AnimState:SetMultColour(1, 0.68, 0.10, pulse)
    Motion.PushHistory(g.history, now, x, y, 0.3, 12)
    local shown = trail_limit(g, g.density)
    local count = math.max(shown, 1)
    for i, tail in ipairs(g.trails) do
        if i <= shown then
            local tx, ty = Motion.SampleTrail(g.history, now - (i / count) * Profiles.trail_lifetime)
            if tx ~= nil then
                set_follow(tail, g.owner, g.anchor, tx, ty)
                tail.AnimState:SetMultColour(1, 0.86, 0.55, (0.36 - i * 0.045) * (g.density < 1 and 0.65 or 1))
                tail.AnimState:SetScale(p.trail_scale * (1 - i * 0.08), p.trail_scale * (1 - i * 0.08), 1)
                tail:Show()
            else
                tail:Hide()
            end
        else
            tail:Hide()
        end
    end
end

local function armor_tick(g)
    if not M.GroupVisible(g) then
        M.Suspend(g)
        M.RefreshBudget()
        return
    end
    local now = GetTime()
    local p = g.profile
    local progress = Motion.ArmorSweep(now, p, g.phase)
    local shown = point_limit(g, g.density)
    for i, point in ipairs(g.points) do
        if progress == nil or i > shown then
            point:Hide()
        else
            local x, y, scale, fade = Motion.ArmorPoint(progress, i, shown, p)
            set_follow(point, g.owner, g.anchor, x, y)
            point.Transform:SetScale(scale * 0.55, scale * 2.2, 1)
            point.Transform:SetRotation((p.tilt or 0) / DEGREES + 18)
            point.AnimState:SetMultColour(1, 0.88, 0.58, 0.58 * fade * (g.density < 1 and 0.7 or 1))
            point:Show()
        end
    end
end

local function ground_weapon_tick(g)
    if not M.GroupVisible(g) then
        M.Suspend(g)
        M.RefreshBudget()
        return
    end
    local now = GetTime()
    local gp = g.profile.ground
    local x0, y0, z0 = g.item.Transform:GetWorldPosition()
    local dx, dy = Motion.GroundWeaponOffset(now, gp, g.phase)
    g.orb.Transform:SetPosition(x0 + dx, y0 + dy, z0)
    g.orb.AnimState:SetMultColour(1, 0.84, 0.42, 0.34 + 0.10 * math.sin(now * 1.1 + (g.phase % 13)))
    Motion.PushHistory(g.history, now, dx, dy, 0.28, 10)
    local shown = math.min(gp.trail or 3, trail_limit(g, g.density))
    local count = math.max(shown, 1)
    for i, tail in ipairs(g.trails) do
        if i <= shown then
            local tx, ty = Motion.SampleTrail(g.history, now - (i / count) * Profiles.trail_lifetime)
            if tx ~= nil then
                tail.Transform:SetPosition(x0 + tx, y0 + ty, z0 - 0.01)
                tail.AnimState:SetMultColour(1, 0.86, 0.55, (0.26 - i * 0.04) * (g.density < 1 and 0.7 or 1))
                tail.AnimState:SetScale(gp.tail_scale * (1 - i * 0.08), gp.tail_scale * (1 - i * 0.08), 1)
                tail:Show()
            else
                tail:Hide()
            end
        else
            tail:Hide()
        end
    end
end

local function ground_armor_tick(g)
    if not M.GroupVisible(g) then
        M.Suspend(g)
        M.RefreshBudget()
        return
    end
    local now = GetTime()
    local gp = g.profile.ground
    local x0, y0, z0 = g.item.Transform:GetWorldPosition()
    local progress = Motion.GroundArmorSweep(now, gp, g.phase)
    local shown = math.min(gp.points or 5, point_limit(g, g.density))
    for i, point in ipairs(g.points) do
        if progress == nil or i > shown then
            point:Hide()
        else
            local dx, dy, scale, fade = Motion.GroundArmorPoint(progress, i, shown, gp)
            point.Transform:SetPosition(x0 + dx, y0 + dy, z0)
            point.Transform:SetScale(scale * 0.55, scale * 2.2, 1)
            point.Transform:SetRotation(18)
            point.AnimState:SetMultColour(1, 0.88, 0.58, 0.52 * fade * (g.density < 1 and 0.7 or 1))
            point:Show()
        end
    end
end

function M.Activate(g, density)
    density = density or 1
    if g.active then
        g.density = density
        return
    end
    g.density = density
    local p = g.profile
    if g.kind == "ground" then
        local gp = p.ground
        g.driver = local_entity()
        if gp.kind == "weapon" then
            g.orb = make_world_orb(gp.scale)
            g.trails = {}
            for i = 1, (gp.trail or 3) do
                g.trails[i] = make_world_tail(gp.tail_scale)
            end
            g.history = {}
            g.task = g.driver:DoPeriodicTask(FRAME * 2, function()
                ground_weapon_tick(g)
            end)
        else
            g.points = {}
            for i = 1, (gp.points or 5) do
                g.points[i] = make_world_point(gp.scale)
            end
            g.task = g.driver:DoPeriodicTask(FRAME * 3, function()
                ground_armor_tick(g)
            end)
        end
    else
        g.driver = local_entity()
        if g.kind == "weapon" then
            g.orb = make_orb(g.owner, g.anchor, p.orb_scale, 0.62)
            g.trails = {}
            for i = 1, (p.trail_count or Profiles.trail_pool) do
                g.trails[i] = make_tail(g.owner, g.anchor, p.trail_scale)
            end
            g.history = {}
            g.task = g.driver:DoPeriodicTask(FRAME, function()
                weapon_tick(g)
            end)
        else
            g.orb = make_orb(g.owner, g.anchor, p.orb_scale, 0.62)
            g.points = {}
            for i = 1, (p.points or 6) do
                g.points[i] = make_point(g.owner, g.anchor, p.point_scale)
            end
            g.orb:Hide()
            g.task = g.driver:DoPeriodicTask(FRAME * 3, function()
                armor_tick(g)
            end)
        end
    end
    g.active = true
end

function M.Suspend(g)
    if g == nil then
        return
    end
    if g.task ~= nil then
        g.task:Cancel()
        g.task = nil
    end
    if g.driver ~= nil then
        destroy(g.driver)
        g.driver = nil
    end
    if g.orb ~= nil then
        destroy(g.orb)
        g.orb = nil
    end
    if g.trails ~= nil then
        for _, v in ipairs(g.trails) do
            destroy(v)
        end
        g.trails = nil
    end
    if g.points ~= nil then
        for _, v in ipairs(g.points) do
            destroy(v)
        end
        g.points = nil
    end
    g.active = false
    g.history = nil
end

function M.DestroyGroup(g)
    if g == nil then
        return
    end
    M.Suspend(g)
    if M.groups[g.key] == g then
        M.groups[g.key] = nil
    end
end

local function key_distance(g)
    if g.kind == "ground" then
        return distance_to_player(g.item)
    end
    return distance_to_player(g.owner)
end

function M.RefreshBudget()
    local list = {}
    for _, g in pairs(M.groups) do
        if M.GroupVisible(g) then
            list[#list + 1] = g
        end
    end
    table.sort(list, function(a, b)
        local da, db = key_distance(a), key_distance(b)
        if da == db then
            return a.key < b.key
        end
        return da < db
    end)
    local limit = M.active_limit
    local density = #list > limit and 0.5 or 1
    for _, g in ipairs(list) do
        g._seen = true
    end
    for i, g in ipairs(list) do
        if i <= limit then
            M.Activate(g, density)
        else
            M.Suspend(g)
        end
    end
    for _, g in pairs(M.groups) do
        if not g._seen then
            M.Suspend(g)
        end
        g._seen = nil
    end
    M.EnsureTicker()
end

function M.EnsureTicker()
    if not client_render() then
        return
    end
    local any = false
    for _ in pairs(M.groups) do
        any = true
        break
    end
    if not any then
        for _ in pairs(M.ground_items) do
            any = true
            break
        end
    end
    if any and M.ticker == nil and TheWorld ~= nil and type(TheWorld.DoPeriodicTask) == "function" then
        M.ticker = TheWorld:DoPeriodicTask(1, function()
            M.RefreshBudget()
            M.RefreshGround()
        end)
    elseif not any and M.ticker ~= nil then
        M.ticker:Cancel()
        M.ticker = nil
    end
end

function M.ClearCarrier(carrier)
    local doomed = {}
    for _, g in pairs(M.groups) do
        if g.carrier == carrier then
            doomed[#doomed + 1] = g
        end
    end
    for _, g in ipairs(doomed) do
        M.DestroyGroup(g)
    end
    M.RefreshBudget()
end

function M.OnCarrierRemoved(carrier)
    M.ClearCarrier(carrier)
end

-- Net variables can replicate in a different order than the carrier itself.
-- Retry a bounded number of times and let rffx_dirty restart the same path;
-- never rely on being the listen-host client.
local function retry_owner_bind(carrier)
    if not valid(carrier) then
        return
    end
    if carrier._rf_owner_retry_task ~= nil then
        return
    end
    local attempts = carrier._rf_owner_retry or 0
    if attempts >= 20 then
        carrier._rf_owner_retry = nil
        M.ClearCarrier(carrier)
        return
    end
    carrier._rf_owner_retry = attempts + 1
    carrier._rf_owner_retry_task = carrier:DoTaskInTime(0.1, function(inst)
        inst._rf_owner_retry_task = nil
        M.RefreshCarrier(inst)
    end)
end

function M.RefreshCarrier(carrier)
    if not client_render() or not valid(carrier) then
        return
    end
    local owner = carrier._owner ~= nil and carrier._owner:value() or nil
    if owner == nil or not valid(owner) then
        retry_owner_bind(carrier)
        return
    end
    carrier._rf_owner_retry = nil
    local phase = carrier._phase ~= nil and carrier._phase:value() or 0
    local head_anchor = (carrier._headanchor ~= nil and carrier._headanchor:value() == 1) and "headbase_hat"
        or "swap_hat"
    local ids = {
        weapon = carrier._weapon ~= nil and carrier._weapon:value() or 0,
        head = carrier._head ~= nil and carrier._head:value() or 0,
        body = carrier._body ~= nil and carrier._body:value() or 0,
    }
    local anchors = { weapon = "swap_object", head = head_anchor, body = "swap_body" }
    for _, slot in ipairs({ "weapon", "head", "body" }) do
        local id = ids[slot]
        local key = tostring(carrier.GUID) .. ":" .. slot
        local p = (id ~= nil and id > 0) and Profiles.ById(id) or nil
        local g = M.groups[key]
        if p == nil then
            if g ~= nil then
                M.DestroyGroup(g)
            end
        elseif g == nil or g.profile ~= p or g.owner ~= owner or g.anchor ~= anchors[slot] then
            if g ~= nil then
                M.DestroyGroup(g)
            end
            g = {
                key = key,
                kind = slot == "weapon" and "weapon" or "armor",
                slot = slot,
                owner = owner,
                carrier = carrier,
                profile = p,
                anchor = anchors[slot],
                phase = phase,
            }
            M.groups[key] = g
        else
            g.phase = phase
        end
    end
    M.EnsureTicker()
    M.RefreshBudget()
end

function M.RegisterGroundItem(item)
    if not client_render() or item == nil then
        return
    end
    M.ground_items[item] = true
    M.RefreshGround()
end

function M.UnregisterGroundItem(item)
    if item == nil then
        return
    end
    M.ground_items[item] = nil
    local key = "ground:" .. tostring(item.GUID)
    local g = M.groups[key]
    if g ~= nil then
        M.DestroyGroup(g)
    end
    M.RefreshBudget()
end

function M.RefreshGround()
    if not client_render() then
        return
    end
    local candidates, stale, known_low = {}, {}, {}
    for item in pairs(M.ground_items) do
        if not valid(item) then
            stale[#stale + 1] = item
        else
            local q, s = State.Read(item)
            local p = Profiles.Get(item.prefab)
            if q ~= nil and (q ~= 8 or s ~= 10) then
                -- Keep the registry self-cleaning even if a dirty event was
                -- missed; no-identity items still use the bounded prune path.
                known_low[#known_low + 1] = item
            elseif
                q == 8
                and s == 10
                and p ~= nil
                and not is_broken(item)
                and not (type(item.IsInLimbo) == "function" and item:IsInLimbo())
            then
                local inv = item.replica and item.replica.inventoryitem
                local held = inv ~= nil and type(inv.IsHeld) == "function" and inv:IsHeld()
                if
                    not held
                    and item.entity ~= nil
                    and item.entity:IsVisible()
                    and distance_to_player(item) <= M.max_distance_sq
                then
                    candidates[#candidates + 1] = { item = item, p = p, d = distance_to_player(item) }
                end
            end
        end
    end
    for _, item in ipairs(stale) do
        M.ground_items[item] = nil
    end
    for _, item in ipairs(known_low) do
        M.ground_items[item] = nil
    end
    table.sort(candidates, function(a, b)
        if a.d == b.d then
            return a.item.GUID < b.item.GUID
        end
        return a.d < b.d
    end)
    local wanted = {}
    for i = 1, math.min(#candidates, M.ground_limit) do
        local c = candidates[i]
        local key = "ground:" .. tostring(c.item.GUID)
        wanted[key] = true
        local g = M.groups[key]
        if g == nil then
            g = { key = key, kind = "ground", item = c.item, profile = c.p, phase = (c.item.GUID or 0) % 255 }
            M.groups[key] = g
        end
    end
    local doomed = {}
    for key, g in pairs(M.groups) do
        if g.kind == "ground" and not wanted[key] then
            doomed[#doomed + 1] = g
        end
    end
    for _, g in ipairs(doomed) do
        M.DestroyGroup(g)
    end
    M.EnsureTicker()
    M.RefreshBudget()
end

function M.Reset()
    for _, g in pairs(M.groups) do
        M.Suspend(g)
    end
    M.groups = {}
    M.ground_items = setmetatable({}, { __mode = "k" })
    if M.ticker ~= nil then
        M.ticker:Cancel()
        M.ticker = nil
    end
end

function M.GroupCount()
    local n = 0
    for _ in pairs(M.groups) do
        n = n + 1
    end
    return n
end

function M.ActiveCount()
    local n = 0
    for _, g in pairs(M.groups) do
        if g.active then
            n = n + 1
        end
    end
    return n
end

return M
