local assets = { Asset("ANIM", "anim/staff_projectile.zip") }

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
    inst.AnimState:SetBank("projectile")
    inst.AnimState:SetBuild("staff_projectile")
    inst.AnimState:PlayAnimation("ice_spin_loop", true)
    inst.AnimState:SetMultColour(0.71, 0.93, 1, 1)
    inst.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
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
        inst._rf_lighter_shot = { owner = attacker, item = item }
    end)
    local hit = projectile.Hit
    projectile.Hit = function(self, target)
        local shot = inst._rf_lighter_shot
        local item = shot ~= nil and shot.item or nil
        local owner = shot ~= nil and shot.owner or nil
        -- The stock projectile resolves the owner again on impact. A gifted or
        -- depleted lighter must not damage a target or charge a different item.
        if
            item == nil
            or not item:IsValid()
            or owner == nil
            or not owner:IsValid()
            or owner.components.health:IsDead()
            or item.components.inventoryitem.owner ~= owner
            or item.components.fueled:IsEmpty()
        then
            self:Stop()
            inst:Remove()
            return
        end
        return hit(self, target)
    end
    inst:DoTaskInTime(3, inst.Remove)
    return inst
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

return Prefab("rf_lighter_lunar_projectile", lunar_projectile, assets), Prefab("rf_lighter_impact_sound", impact_sound)
