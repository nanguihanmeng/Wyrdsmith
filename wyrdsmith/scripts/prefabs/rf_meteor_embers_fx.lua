local bank = "rf_meteor_embers"
local assets = { Asset("ANIM", "anim/" .. bank .. ".zip") }

local function show_embers(proxy)
    local fx = CreateEntity()
    fx.entity:AddTransform()
    fx.entity:AddAnimState()
    fx.entity:SetCanSleep(false)
    fx:AddTag("FX")
    fx:AddTag("NOCLICK")
    fx.persists = false

    fx.Transform:SetFromProxy(proxy.GUID)
    fx.AnimState:SetBank(bank)
    fx.AnimState:SetBuild(bank)
    fx.AnimState:PlayAnimation("burst")
    fx.AnimState:SetFinalOffset(3)
    fx.AnimState:SetLightOverride(1)
    fx.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
    fx:ListenForEvent("animover", fx.Remove)
    fx:DoTaskInTime(1, fx.Remove)
end

local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")

    if not TheNet:IsDedicated() then
        -- Wait one frame for the replicated position before playing the local animation.
        inst:DoTaskInTime(0, show_embers)
    end
    inst.entity:SetPristine()

    if TheWorld.ismastersim then
        inst.persists = false
        inst:DoTaskInTime(0.55, inst.Remove)
    end
    return inst
end

return Prefab("rf_meteor_embers_fx", fn, assets)
