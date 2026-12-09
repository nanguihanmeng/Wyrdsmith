local NativeSpecials = require("randomforge/equipment/coverage_specials")
local Rules = require("randomforge/equipment/coverage_special_rules")
local Extended = require("randomforge/equipment/coverage_extended")
local M = {}
local function native_enabled(identity)
    local r = identity.record
    return r ~= nil
        and identity.quarantine == nil
        and r.versions ~= nil
        and r.versions.coverage_specials == Rules.version
        and Rules.Profile(identity.inst.prefab) ~= nil
        and not identity.inst:HasTag("broken")
end
function M.CanApply(identity)
    return (not native_enabled(identity) or NativeSpecials.CanApply(identity)) and Extended.CanApply(identity)
end
function M.Apply(identity)
    if native_enabled(identity) then
        if not NativeSpecials.Apply(identity) then
            return false
        end
    else
        NativeSpecials.Remove(identity)
    end
    return Extended.Apply(identity)
end
function M.Remove(identity)
    NativeSpecials.Remove(identity)
    Extended.Remove(identity)
end
function M.OnSpawn(inst)
    NativeSpecials.OnSpawn(inst)
end
return M
