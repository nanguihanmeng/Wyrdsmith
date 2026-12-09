-- Read-only, per-player UI snapshot. This is deliberately separate from the
-- rf_item_state identity record; it is never saved with the world.
local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddNetwork()
    inst:AddTag("rf_display_state")
    inst:AddTag("NOCLICK")

    inst._rf_ui_owner = net_entity(inst.GUID, "wyrdsmith_ui.snapshot.owner", "wyrdsmith_ui_snapshot_dirty")
    inst._rf_ui_item = net_entity(inst.GUID, "wyrdsmith_ui.snapshot.item", "wyrdsmith_ui_snapshot_dirty")
    inst._rf_ui_damage = net_float(inst.GUID, "wyrdsmith_ui.snapshot.damage", "wyrdsmith_ui_snapshot_dirty")
    inst._rf_ui_absorption = net_float(inst.GUID, "wyrdsmith_ui.snapshot.absorption", "wyrdsmith_ui_snapshot_dirty")
    inst._rf_ui_planar = net_float(inst.GUID, "wyrdsmith_ui.snapshot.planar", "wyrdsmith_ui_snapshot_dirty")
    inst._rf_ui_flags = net_byte(inst.GUID, "wyrdsmith_ui.snapshot.flags", "wyrdsmith_ui_snapshot_dirty")
    inst._rf_ui_refine = net_byte(inst.GUID, "wyrdsmith_ui.snapshot.refine", "wyrdsmith_ui_snapshot_dirty")
    inst._rf_ui_planar_damage =
        net_float(inst.GUID, "wyrdsmith_ui.snapshot.planar_damage", "wyrdsmith_ui_snapshot_dirty")
    inst._rf_ui_unscaled_defense =
        net_float(inst.GUID, "wyrdsmith_ui.snapshot.unscaled_defense", "wyrdsmith_ui_snapshot_dirty")
    inst._rf_ui_refine2 = net_byte(inst.GUID, "wyrdsmith_ui.snapshot.refine2", "wyrdsmith_ui_snapshot_dirty")
    inst._rf_ui_refine3 = net_byte(inst.GUID, "wyrdsmith_ui.snapshot.refine3", "wyrdsmith_ui_snapshot_dirty")

    -- Must be set on every endpoint before SetPristine so the snapshot is
    -- never serialized into the world save.
    inst.persists = false
    inst.entity:SetPristine()

    if not TheWorld.ismastersim then
        -- The client only reads the netvars. It must not SetParent (that would
        -- fight the server-side parent) and must not create local state.
        --
        -- The RPC can reference the new entity before its netvars replicate.
        -- Accept on each dirty event (or once after replication) instead of
        -- polling; an owner that is not ThePlayer yet waits for the next
        -- dirty event rather than being dropped permanently.
        local function accept_for_local(inst)
            local player = rawget(_G, "ThePlayer") or _G.ThePlayer
            if player == nil then
                return
            end
            local owner = inst._rf_ui_owner ~= nil and inst._rf_ui_owner:value() or nil
            if owner ~= player then
                return
            end
            local DisplayState = require("randomforge/presentation/display_state")
            DisplayState.AcceptSnapshot(inst)
        end
        inst:ListenForEvent("wyrdsmith_ui_snapshot_dirty", accept_for_local)
        inst.OnEntityReplicated = accept_for_local
        inst:ListenForEvent("onremove", function(removed)
            local DisplayState = require("randomforge/presentation/display_state")
            if type(DisplayState.ReleaseSnapshot) == "function" then
                DisplayState.ReleaseSnapshot(removed)
            end
        end)
        return inst
    end

    function inst:SetOwner(owner)
        self._rf_ui_owner:set(owner)
        if owner ~= nil and owner:IsValid() and owner.entity ~= nil then
            self.entity:SetParent(owner.entity)
        end
    end

    function inst:SetSnapshot(
        item,
        damage,
        absorption,
        planar,
        flags,
        refine,
        planar_damage,
        unscaled_defense,
        refine2,
        refine3
    )
        self._rf_ui_item:set(item)
        self._rf_ui_damage:set(damage or 0)
        self._rf_ui_absorption:set(absorption or 0)
        self._rf_ui_planar:set(planar or 0)
        self._rf_ui_flags:set(flags or 0)
        self._rf_ui_refine:set(refine or 0)
        self._rf_ui_planar_damage:set(planar_damage or 0)
        self._rf_ui_unscaled_defense:set(unscaled_defense or 0)
        self._rf_ui_refine2:set(refine2 or 0)
        self._rf_ui_refine3:set(refine3 or 0)
    end

    return inst
end

return Prefab("rf_display_state", fn)
