-- D82/D83 ultimate FX prefabs.
--
-- rf_ultimate_hitfx: the original brief, silent hit flash (networked, transient).
-- rf_ultimate_fxcarrier: a tiny networked carrier holding *only* owner/profile
-- variables. Every visible orb, tail and armour glint is created locally by
-- randomforge/presentation/glint_render with CreateEntity and never sent over the network.
--
-- Lifecycle: the server owns the .3s removal of the networked hit FX. A client
-- only fades its local animation to alpha 0 and cancels its local fade task; it
-- must never Remove() a networked entity.
--
-- Native resources:
--   anim/wortox_soul_ball.zip  -- idle_loop, referenced by prefabs/wortox_soul.lua
--   anim/carnival_sparkle.zip  -- sparkle, used for the tail and armour points
-- The soul animation is tinted warm gold; no compiled asset is fabricated.

local Render = require("randomforge/presentation/glint_render")

local assets = {
    Asset("ANIM", "anim/carnival_sparkle.zip"),
    Asset("ANIM", "anim/wortox_soul_ball.zip"),
}

local function fx_base()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false
    inst.AnimState:SetBank("carnival_sparkle")
    inst.AnimState:SetBuild("carnival_sparkle")
    inst.AnimState:PlayAnimation("sparkle")
    inst.AnimState:SetMultColour(1, 0.86, 0.57, 0)
    inst.AnimState:SetLightOverride(0.65)
    inst.AnimState:SetFinalOffset(2)
    inst.entity:SetPristine()
    return inst
end

local function hitfn()
    local inst = fx_base()
    if not TheNet:IsDedicated() then
        local start = GetTime()
        local task
        task = inst:DoPeriodicTask(FRAMES, function()
            local t = (GetTime() - start) / 0.24
            if t >= 1 then
                inst.AnimState:SetMultColour(1, 0.86, 0.57, 0)
                task:Cancel()
                -- Client-side lifetime ends at alpha 0. The server below owns
                -- the actual network entity removal.
                return
            end
            inst.AnimState:SetMultColour(1, 0.86, 0.57, 0.34 * math.sin(math.pi * t))
        end)
    end
    if TheWorld.ismastersim then
        inst:DoTaskInTime(0.3, function(inst2)
            inst2:Remove()
        end)
    end
    return inst
end

local function carrierfn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false

    -- Ordered layout is identical on server and clients. These are the only
    -- networked values in the new appearance; motion is entirely local.
    inst._owner = net_entity(inst.GUID, "rf_ultimate_fxcarrier.owner", "rffx_dirty")
    inst._weapon = net_byte(inst.GUID, "rf_ultimate_fxcarrier.weapon", "rffx_dirty")
    inst._head = net_byte(inst.GUID, "rf_ultimate_fxcarrier.head", "rffx_dirty")
    inst._body = net_byte(inst.GUID, "rf_ultimate_fxcarrier.body", "rffx_dirty")
    inst._headanchor = net_byte(inst.GUID, "rf_ultimate_fxcarrier.headanchor", "rffx_dirty")
    inst._phase = net_byte(inst.GUID, "rf_ultimate_fxcarrier.phase", "rffx_dirty")

    inst.entity:SetPristine()

    inst.OnEntityReplicated = function()
        Render.RefreshCarrier(inst)
        inst:DoTaskInTime(0, function(inst2)
            if inst2:IsValid() then
                Render.RefreshCarrier(inst2)
            end
        end)
    end
    inst:ListenForEvent("rffx_dirty", function(inst2)
        Render.RefreshCarrier(inst2)
    end)
    inst:ListenForEvent("onremove", function(inst2)
        Render.OnCarrierRemoved(inst2)
    end)

    if not TheWorld.ismastersim then
        return inst
    end

    function inst:SetVisual(owner, weapon, head, body, headanchor, phase)
        self._owner:set(owner)
        self._weapon:set(weapon or 0)
        self._head:set(head or 0)
        self._body:set(body or 0)
        self._headanchor:set(headanchor or 0)
        self._phase:set(phase or 0)
        if not TheNet:IsDedicated() then
            Render.RefreshCarrier(self)
        end
    end

    return inst
end

return Prefab("rf_ultimate_hitfx", hitfn, assets), Prefab("rf_ultimate_fxcarrier", carrierfn, assets)
