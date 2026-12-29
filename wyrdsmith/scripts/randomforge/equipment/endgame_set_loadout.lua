local Rules = require("randomforge/equipment/endgame_set_rules")
local Version = require("randomforge/equipment/coverage_extended_rules").version
local M = {}

function M.Quality(item)
    if item == nil or not item:IsValid() or item:HasTag("broken") then
        return 0
    end
    local identity = item.components.rf_identity
    local record = identity and identity.record
    return record
            and not identity:IsQuarantined()
            and record.versions
            and record.versions.coverage_specials == Version
            and record.quality
        or 0
end

function M.Read(inventory)
    local head = inventory:GetEquippedItem(EQUIPSLOTS.HEAD)
    local body = inventory:GetEquippedItem(EQUIPSLOTS.BODY)
    local weapon = inventory:GetEquippedItem(EQUIPSLOTS.HANDS)
    local head_quality, body_quality = M.Quality(head), M.Quality(body)
    local paired = math.min(head_quality, body_quality)
    local lunar_head = head ~= nil and head.prefab == Rules.lunar.head and head_quality or 0
    local lunar_body = body ~= nil and Rules.lunar.body[body.prefab] and body_quality or 0
    local void_head = head ~= nil and head.prefab == Rules.void.head and head_quality or 0
    local void_body = body ~= nil and Rules.void.body[body.prefab] and body_quality or 0
    return {
        head = head,
        body = body,
        weapon = weapon,
        weapon_quality = M.Quality(weapon),
        lunar_head = lunar_head,
        lunar_body = lunar_body,
        void_head = void_head,
        void_body = void_body,
        lunar_pair = lunar_head > 2 and lunar_body > 2 and paired or 0,
        void_pair = void_head > 2 and void_body > 2 and paired or 0,
    }
end

return M
