-- D82 thin native adapter.
--
-- There is deliberately no card, no position math and no follow handler here.
-- Mouse inventory and container tooltips use ItemTile's own tooltip string;
-- ground tooltips use the native Hoverer OnUpdate hook.  The native font,
-- quality colour, scale, mouse following and action hint stay untouched.
local Rules = require("randomforge/equipment/quality_rules")
local State = require("randomforge/equipment/identity_state")
local HistoryState = require("randomforge/history/history_state")
local DisplayState = require("randomforge/presentation/display_state")
local Tooltip = require("randomforge/presentation/tooltip")
local Refine = require("randomforge/refinement/slot_rules")
local Reforge = require("randomforge/refinement/reforge")
local Ledger = require("randomforge/presentation/ledger_client")
local OreInfo = require("randomforge/presentation/ore_info")
local WreathRules = require("randomforge/equipment/wreath_rules")

local M = {}

local function input()
    return rawget(_G, "TheInput") or TheInput
end

local function valid(v)
    return v ~= nil and type(v.IsValid) == "function" and v:IsValid()
end

local function controller_attached(inp)
    return inp ~= nil and type(inp.ControllerAttached) == "function" and inp:ControllerAttached()
end

local function shift_down(inp)
    if inp == nil or type(inp.IsKeyDown) ~= "function" then
        return false
    end
    local keys = {}
    if KEY_SHIFT ~= nil then
        keys[#keys + 1] = KEY_SHIFT
    end
    if KEY_LSHIFT ~= nil then
        keys[#keys + 1] = KEY_LSHIFT
    end
    if KEY_RSHIFT ~= nil then
        keys[#keys + 1] = KEY_RSHIFT
    end
    for _, key in ipairs(keys) do
        if inp:IsKeyDown(key) then
            return true
        end
    end
    return false
end

local function expanded_now(inp)
    inp = inp or input()
    if inp == nil then
        return false
    end
    if controller_attached(inp) then
        return type(inp.IsControlPressed) == "function" and inp:IsControlPressed(CONTROL_CAM_AND_INV_MODIFIER) or false
    end
    return shift_down(inp)
end

M.Expanded = expanded_now

local function read_state(item)
    if not valid(item) then
        return nil
    end
    local ok, q, s, code = pcall(State.Read, item)
    if not ok or q == nil then
        return nil
    end
    return q, s, code
end

local function get_values(item)
    local ok, values = pcall(DisplayState.Get, item)
    if ok and type(values) == "table" then
        return values
    end
    return nil
end

local function request(item)
    if item == nil or item._rf_remnant_source ~= nil then
        return
    end
    pcall(DisplayState.Request, item)
end

local function read_history(item)
    local ok, history, status, reforges = pcall(HistoryState.Read, item)
    if not ok then
        return nil, "unknown"
    end
    return history, status, reforges
end

local function history_payload(item, expanded)
    local state = item._rf_history_entity
    if (expanded or item.prefab == Reforge.prefab) and valid(state) and state._history_owner == item then
        return state._payload:value()
    end
end

local function wreath_context(item)
    if item.prefab ~= WreathRules.prefab then
        return nil
    end
    local player = ThePlayer
    local inventory = player and player.replica and player.replica.inventory
    if
        inventory == nil
        or player.prefab ~= "wendy"
        or player:HasTag("playerghost")
        or inventory:GetEquippedItem(EQUIPSLOTS.HEAD) ~= item
    then
        return nil
    end
    -- Wendy's native skill tree mirrors these tags to Abigail.
    local shadow = player:HasTag("player_shadow_aligned")
    local lunar = player:HasTag("player_lunar_aligned")
    if shadow ~= lunar then
        return shadow and "shadow" or "lunar"
    end
    return "wendy"
end

local function signature(item, q, s, values, expanded, code, context)
    local flags = values and values.flags or 0
    return table.concat({
        tostring(item),
        tostring(q),
        tostring(s),
        tostring(code),
        tostring(flags),
        tostring(values and values.damage),
        tostring(values and values.absorption),
        tostring(values and values.planar),
        context or "",
        expanded and "1" or "0",
    }, "|")
end

local function reposition(hoverer)
    if type(hoverer.UpdatePosition) ~= "function" then
        return
    end
    local inp = input()
    if inp == nil or type(inp.GetScreenPosition) ~= "function" then
        return
    end
    local ok, pos = pcall(inp.GetScreenPosition, inp)
    if ok and pos ~= nil then
        pcall(hoverer.UpdatePosition, hoverer, pos.x, pos.y)
    end
end

local function native_text(text)
    if text == nil or type(text.GetString) ~= "function" then
        return nil
    end
    local ok, value = pcall(text.GetString, text)
    return ok and value or nil
end

--------------------------------------------------------------------------------
-- Inventory / equipment / container / controller tile path
--------------------------------------------------------------------------------

local function key_is_shift(key)
    return (KEY_SHIFT ~= nil and key == KEY_SHIFT)
        or (KEY_LSHIFT ~= nil and key == KEY_LSHIFT)
        or (KEY_RSHIFT ~= nil and key == KEY_RSHIFT)
end

local function remove_key_handler(tile)
    local handler = tile._rf_native_key
    tile._rf_native_key = nil
    if handler == nil then
        return
    end
    if type(handler.Remove) == "function" then
        pcall(handler.Remove, handler)
    elseif type(handler.remove) == "function" then
        pcall(handler.remove, handler)
    end
end

local function add_key_handler(tile)
    if tile._rf_native_key ~= nil then
        return
    end
    local inp = input()
    if inp == nil or type(inp.AddKeyHandler) ~= "function" then
        return
    end
    local ok, handler = pcall(inp.AddKeyHandler, inp, function(key, down)
        if key_is_shift(key) and type(tile.UpdateTooltip) == "function" then
            pcall(tile.UpdateTooltip, tile)
        end
    end)
    if ok then
        tile._rf_native_key = handler
    end
end

-- Single formatter for both native entry points.  It samples identity,
-- display values and history once and returns the formatted block plus the
-- inputs the tile path needs for its signature.
function M.FormatItem(item, controller)
    local q, s, code = read_state(item)
    if q == nil then
        return nil
    end
    request(item)
    local values = get_values(item)
    local expanded = expanded_now()
    local history, status, reforges
    if expanded or item.prefab == Reforge.prefab then
        history, status, reforges = read_history(item)
    end
    local can_reforge = expanded and Reforge.CanOffer(item)
    local context = expanded and wreath_context(item) or nil
    local block =
        Tooltip.Format(item, q, s, values, history, status, expanded, code, reforges, can_reforge, controller, context)
    local show_effects = expanded and not (item.prefab == "lighter" and item:HasTag("fueldepleted"))
    local count = State.ReadRefineSlots ~= nil and State.ReadRefineSlots(item) or 1
    for slot = 1, count do
        local refine = State.ReadRefine(item, slot)
        local profile = Refine.Get(refine)
        if profile ~= nil then
            block = (block ~= nil and block ~= "" and block .. "\n" or "") .. "精炼 · " .. profile.name
            if show_effects then
                block = block .. "\n" .. Refine.Describe(refine)
            end
        end
    end
    return block, q, s, code, values, expanded, context
end

local function build_block(tile)
    if not valid(tile.item) then
        tile._rf_native_sig = nil
        return nil
    end

    local block, q, s, code, values, expanded, context = M.FormatItem(tile.item)
    if q == nil then
        tile._rf_native_sig = nil
        return nil
    end
    tile._rf_native_sig = signature(tile.item, q, s, values, expanded, code, context)
    tile._rf_native_history = history_payload(tile.item, expanded)
    local rank = Ledger.RankLine(tile.item)
    if rank ~= nil then
        block = block ~= nil and block ~= "" and block .. "\n" .. rank or rank
    end
    if block == nil or block == "" then
        return nil
    end
    return block
end

local function insert_block(native, block)
    if native:find(block, 1, true) ~= nil then
        return native
    end
    local first, rest = native:match("^([^\n]*)\n(.*)$")
    if first ~= nil then
        return first .. "\n" .. block .. "\n" .. rest
    elseif native ~= "" then
        return native .. "\n" .. block
    end
    return block
end

-- The native ItemTile:UpdateTooltip already calls GetDescriptionString and
-- stores the result with SetTooltip.  Wrapping only GetDescriptionString
-- therefore keeps the mouse HUD tooltip path in one place.
function M.InstallTile(tile)
    if tile == nil or tile._rf_native_tile then
        return
    end
    tile._rf_native_tile = true

    local describe = tile.GetDescriptionString
    tile._rf_native_describe = describe
    tile.GetDescriptionString = function(self, ...)
        local native = describe ~= nil and describe(self, ...) or ""
        if type(native) ~= "string" then
            native = ""
        end
        if valid(self.item) and OreInfo.IsOre(self.item.prefab) then
            self._rf_ore_expanded = expanded_now()
            local info = self._rf_ore_expanded and OreInfo.Describe(self.item.prefab)
            return info and insert_block(native, info) or native
        end
        local block = build_block(self)
        if block == nil then
            return native
        end
        return insert_block(native, block)
    end

    local gain = tile.OnGainFocus
    tile.OnGainFocus = function(self, ...)
        local result
        if gain ~= nil then
            result = gain(self, ...)
        end
        add_key_handler(self)
        request(self.item)
        if gain == nil and type(self.UpdateTooltip) == "function" then
            pcall(self.UpdateTooltip, self)
        end
        return result
    end

    local lose = tile.OnLoseFocus
    tile.OnLoseFocus = function(self, ...)
        remove_key_handler(self)
        self._rf_native_sig = nil
        local result
        if lose ~= nil then
            result = lose(self, ...)
        end
        return result
    end

    local function cleanup()
        remove_key_handler(tile)
        tile._rf_native_tile = nil
        tile._rf_native_sig = nil
        tile._rf_native_history = nil
        if tile._rf_native_describe ~= nil then
            tile.GetDescriptionString = tile._rf_native_describe
            tile._rf_native_describe = nil
        end
    end

    if tile.inst ~= nil and type(tile.inst.ListenForEvent) == "function" then
        pcall(tile.inst.ListenForEvent, tile.inst, "onremove", cleanup)
    end
end

-- Called from the native Hoverer tick.  Only a focused tile whose sampled
-- values/identity changed is rebuilt; the throttle in DisplayState prevents a
-- per-frame RPC storm while a snapshot is still in flight.
function M.RefreshTile(tile)
    if tile == nil or not tile._rf_native_tile or not tile.focus then
        return
    end
    if valid(tile.item) and OreInfo.IsOre(tile.item.prefab) then
        if tile._rf_ore_expanded ~= expanded_now() then
            pcall(tile.UpdateTooltip, tile)
        end
        return
    end
    local q, s, code = read_state(tile.item)
    if q == nil then
        if tile._rf_native_sig ~= nil then
            tile._rf_native_sig = nil
            pcall(tile.UpdateTooltip, tile)
        end
        return
    end
    request(tile.item)
    local values = get_values(tile.item)
    local expanded = expanded_now()
    local context = expanded and wreath_context(tile.item) or nil
    if
        signature(tile.item, q, s, values, expanded, code, context) ~= tile._rf_native_sig
        or history_payload(tile.item, expanded) ~= tile._rf_native_history
    then
        pcall(tile.UpdateTooltip, tile)
    end
end

--------------------------------------------------------------------------------
-- Native Hoverer ground path
--------------------------------------------------------------------------------

local function ground_target(owner)
    local inp = input()
    if inp == nil or controller_attached(inp) then
        return nil
    end
    if owner == nil or valid(owner._rf_ui_hover_item) then
        return nil
    end

    -- Any HUD control under the mouse blocks the world entity behind it.
    if type(inp.GetHUDEntityUnderMouse) == "function" then
        local ok, hud = pcall(inp.GetHUDEntityUnderMouse, inp)
        if ok and hud ~= nil then
            return nil
        end
    end

    if type(inp.GetWorldEntityUnderMouse) ~= "function" then
        return nil
    end
    local ok, entity = pcall(inp.GetWorldEntityUnderMouse, inp)
    if not ok or not valid(entity) then
        return nil
    end
    if Rules.Adapter(entity.prefab) == nil and entity._rf_remnant_source == nil then
        return nil
    end
    if read_state(entity) == nil then
        return nil
    end
    return entity
end

M.PickGroundTarget = ground_target

-- The ground path is only allowed when the native Hoverer itself would show an
-- action line: mouse input, visible actions, no front-end/forcehide state.
local function ground_allowed(hoverer, owner)
    if hoverer.forcehide or hoverer.isFE or hoverer.shown == false then
        return false
    end
    if owner == nil then
        return false
    end

    if type(owner.IsActionsVisible) ~= "function" then
        return false
    end
    local ok, visible = pcall(owner.IsActionsVisible, owner)
    if not ok or not visible then
        return false
    end

    local pc = owner.components and owner.components.playercontroller
    if pc == nil or type(pc.UsingMouse) ~= "function" then
        return false
    end
    local mouse_ok, using_mouse = pcall(pc.UsingMouse, pc)
    if not mouse_ok or not using_mouse then
        return false
    end

    -- HUD/override text owns the native string; never append world lines to it.
    local controls = owner.HUD and owner.HUD.controls
    if controls ~= nil and type(controls.GetTooltip) == "function" then
        local tip_ok, tip = pcall(controls.GetTooltip, controls)
        if tip_ok and tip ~= nil then
            return false
        end
    end
    if type(pc.GetHoverTextOverride) == "function" then
        local override_ok, override = pcall(pc.GetHoverTextOverride, pc)
        if override_ok and override ~= nil then
            return false
        end
    end

    return true
end

-- Undo only the text this adapter wrote.  The colour is whatever the native
-- OnUpdate produced for this frame; an older stored colour must never be put
-- back over a new target/HUD colour.  hoverer.str is this frame's native text.
local function deactivate_ground(hoverer)
    local applied = hoverer._rf_native_applied
    if applied == nil then
        return
    end
    hoverer._rf_native_applied = nil

    local text = hoverer.text
    if text == nil then
        return
    end
    local native = type(hoverer.str) == "string" and hoverer.str or ""
    if type(text.SetString) == "function" then
        pcall(text.SetString, text, native)
    end
    if native ~= "" and text.shown ~= false then
        reposition(hoverer)
    end
end

local function update_ground(hoverer)
    local text = hoverer.text
    local owner = hoverer.owner or rawget(_G, "ThePlayer") or ThePlayer
    -- hoverer.str is the value the native OnUpdate produced for this frame.
    local native = type(hoverer.str) == "string" and hoverer.str or nil
    if text == nil or native == nil or native == "" or not ground_allowed(hoverer, owner) then
        deactivate_ground(hoverer)
        return
    end

    local block, q
    local item
    local inp = input()
    if expanded_now() and inp ~= nil and inp:GetHUDEntityUnderMouse() == nil then
        local ore = inp:GetWorldEntityUnderMouse()
        if valid(ore) and OreInfo.IsOre(ore.prefab) then
            block = OreInfo.Describe(ore.prefab)
        end
    end
    if block == nil then
        item = ground_target(owner)
        if item ~= nil then
            block, q = M.FormatItem(item)
            if block == "" then
                block = nil
            end
        end
    end
    if block == nil then
        deactivate_ground(hoverer)
        return
    end

    -- Always rebuild from the native value; never from our own previous text,
    -- so repeated frames cannot accumulate the block.
    local combined = native:find(block, 1, true) ~= nil and native or (native .. "\n" .. block)
    local current = native_text(text)
    local changed = current ~= combined
    if changed and type(text.SetString) == "function" then
        pcall(text.SetString, text, combined)
    end
    if (changed or text.shown == false) and type(text.Show) == "function" then
        pcall(text.Show, text)
    end

    -- Quality colour belongs to the native text object; the font, scale,
    -- following and secondary action line remain native.
    local quality = Rules.qualities[q]
    local wet = item ~= nil and type(item.GetIsWet) == "function" and item:GetIsWet()
    if not wet and quality ~= nil and type(text.SetColour) == "function" then
        pcall(text.SetColour, text, unpack(quality.color))
    end

    local previous = hoverer._rf_native_applied
    hoverer._rf_native_applied = combined
    if previous ~= combined then
        reposition(hoverer)
    end
end

function M.InstallHoverer(hoverer)
    if hoverer == nil or hoverer._rf_native_hoverer then
        return
    end
    hoverer._rf_native_hoverer = true

    local update = hoverer.OnUpdate
    hoverer.OnUpdate = function(self, dt, ...)
        if self._rf_native_destroyed then
            return
        end
        local result
        if update ~= nil then
            result = update(self, dt, ...)
        end

        local ok = pcall(function()
            local owner = self.owner or rawget(_G, "ThePlayer") or ThePlayer
            if owner ~= nil then
                M.RefreshTile(owner._rf_ui_hover_tile)
            end
            update_ground(self)
        end)
        if not ok then
            deactivate_ground(self)
        end
        return result
    end

    local function cleanup()
        if hoverer._rf_native_destroyed then
            return
        end
        hoverer._rf_native_destroyed = true
        deactivate_ground(hoverer)
        hoverer._rf_native_hoverer = nil
        if hoverer.inst ~= nil and type(hoverer.inst.RemoveEventCallback) == "function" then
            pcall(hoverer.inst.RemoveEventCallback, hoverer.inst, "onremove", cleanup)
        end
        local owner = hoverer.owner
        if owner ~= nil and type(owner.RemoveEventCallback) == "function" then
            pcall(owner.RemoveEventCallback, owner, "onremove", cleanup)
        end
    end

    if hoverer.inst ~= nil and type(hoverer.inst.ListenForEvent) == "function" then
        pcall(hoverer.inst.ListenForEvent, hoverer.inst, "onremove", cleanup)
    end
    if hoverer.owner ~= nil and type(hoverer.owner.ListenForEvent) == "function" then
        pcall(hoverer.owner.ListenForEvent, hoverer.owner, "onremove", cleanup)
    end
end

return M
