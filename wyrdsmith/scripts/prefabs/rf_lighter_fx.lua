local bank = "rf_lighter_visuals"
local assets = { Asset("ANIM", "anim/" .. bank .. ".zip") }
local MakeLighterFire = require("prefabs/lighterfire_common")
local State = require("randomforge/equipment/lighter_state")

local function held_flame(inst, build, animation, size)
    inst.entity:AddAnimState()
    inst.AnimState:SetBank(build)
    inst.AnimState:SetBuild(build)
    inst.AnimState:PlayAnimation(animation, true)
    inst.AnimState:SetScale(size, size)
    inst.AnimState:SetFinalOffset(3)
    inst.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
end

local function held_shadow_flame(inst)
    -- Use the same animation and tint as nightlight_flame, on the lighter's
    -- existing light and sound rig. Level 1 fits the hand-held flame.
    held_flame(inst, "campfire_fire", "level1", 0.62)
    inst.AnimState:SetMultColour(0, 0, 0, 0.6)
end

local function held_lunar_flame(inst)
    -- This loop is used by the breath FX spawned by Willow's Lunar Flame.
    held_flame(inst, "warg_mutated_breath_fx", "flame1_loop", 0.25)
    inst.AnimState:SetMultColour(1, 1, 1, 0.88)
    inst.AnimState:SetLightOverride(0.65)
end

local function held_flame_offsets(inst)
    inst.fx_offset_x, inst.fx_offset_y = 56, -40
end

local function animate(inst, clip, loop)
    inst.AnimState:SetBank(bank)
    inst.AnimState:SetBuild(bank)
    inst.AnimState:PlayAnimation(clip, loop)
    inst.AnimState:SetFinalOffset(2)
    inst.AnimState:SetLightOverride(1)
    if clip == "normal" or clip == "lunar" or clip == "splash" or clip == "projectile" then
        inst.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
    end
end

local function lunar_projectile()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    MakeInventoryPhysics(inst)
    RemovePhysicsColliders(inst)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst:AddTag("projectile")
    animate(inst, "projectile", true)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end

    inst.persists = false
    inst:AddComponent("projectile")
    local projectile = inst.components.projectile
    projectile:SetSpeed(40)
    projectile:SetOnHitFn(inst.Remove)
    projectile:SetOnMissFn(inst.Remove)
    projectile:SetOnThrownFn(function(_, item, _, attacker)
        inst._rf_lighter_shot = State.CaptureShot(item, attacker)
    end)
    local hit = projectile.Hit
    projectile.Hit = function(self, target)
        if not State.CanLandShot(inst._rf_lighter_shot) then
            self:Stop()
            inst:Remove()
            return
        end
        return hit(self, target)
    end
    inst:DoTaskInTime(3, inst.Remove)
    return inst
end

local function impact_prefab(clip)
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        animate(inst, clip, false)
        inst.entity:SetPristine()
        if TheWorld.ismastersim then
            inst.persists = false
            inst:ListenForEvent("animover", inst.Remove)
            inst:DoTaskInTime(1.2, inst.Remove)
        end
        return inst
    end
    return Prefab("rf_lighter_" .. clip .. "_fx", fn, assets)
end

local function impact_sound()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddSoundEmitter()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if TheWorld.ismastersim then
        inst.persists = false
        inst:DoTaskInTime(2, inst.Remove)
    end
    return inst
end

return MakeLighterFire(
    "rf_lighter_shadow_flame",
    { Asset("ANIM", "anim/campfire_fire.zip") },
    nil,
    held_shadow_flame,
    held_flame_offsets
),
    MakeLighterFire(
        "rf_lighter_lunar_flame",
        { Asset("ANIM", "anim/warg_mutated_breath_fx.zip") },
        nil,
        held_lunar_flame,
        held_flame_offsets
    ),
    Prefab("rf_lighter_lunar_projectile", lunar_projectile, assets),
    Prefab("rf_lighter_impact_sound", impact_sound),
    impact_prefab("normal"),
    impact_prefab("lunar"),
    impact_prefab("splash"),
    impact_prefab("shadow"),
    impact_prefab("shadow_full")
