local assets = { Asset("ANIM", "anim/forcefield.zip") }

local function close(inst)
    inst._closing:set(true)
    inst.AnimState:PlayAnimation("close")
    inst.Light:Enable(false)
    inst:DoTaskInTime(0.6, inst.Remove)
end

local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddSoundEmitter()
    inst.entity:AddLight()
    inst.entity:AddNetwork()
    inst.AnimState:SetBank("forcefield")
    inst.AnimState:SetBuild("forcefield")
    inst.AnimState:PlayAnimation("open")
    inst.AnimState:PushAnimation("idle_loop", true)
    inst.AnimState:SetMultColour(0.28, 0.72, 1, 1)
    inst.AnimState:SetAddColour(0.52, 0.68, 0.84, 0)
    inst.AnimState:SetLightOverride(1)
    inst.Light:SetRadius(3)
    inst.Light:SetIntensity(0.9)
    inst.Light:SetFalloff(0.9)
    inst.Light:SetColour(0.80, 0.88, 1)
    inst.Light:Enable(true)
    inst.Light:EnableClientModulation(true)
    inst.SoundEmitter:PlaySound("dontstarve/wilson/forcefield_LP", "loop")
    inst._closing = net_bool(inst.GUID, "rf_wreath_forcefieldfx.closing", "rf_wreath_fx_close")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        inst:ListenForEvent("rf_wreath_fx_close", function()
            inst.AnimState:PlayAnimation("close")
            inst.Light:Enable(false)
        end)
        return inst
    end
    inst.kill_fx = close
    return inst
end

return Prefab("rf_wreath_forcefieldfx", fn, assets)
