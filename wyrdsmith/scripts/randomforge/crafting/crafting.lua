-- Crafting source boundary for the native Builder.DoBuild chain.
--
-- The builditem event only describes the first spawned product. Native
-- DoBuild spawns the remaining numtogive products directly, so those items
-- must be observed as they are returned by SpawnPrefab. Only calls made by
-- the audited native DoBuild function itself are accepted; products spawned
-- by an override_numtogive_fn, onBuild, or another proc are not.
--
-- This module also owns the optional "newly crafted ultimate" submission
-- boundary used by the server announcement feature. A sink is injected by
-- modmain (this module never requires the announcement implementation). The
-- sink is called once per qualifying new product, only after the native
-- DoBuild call returned true and the SpawnPrefab/frame context was restored,
-- with an immutable plain-table snapshot { prefab, quality, strength,
-- forger, day, season }. Assignment, RNG, materials and native return/errors are
-- unchanged whether or not a sink is installed.
local M = {}
local G = _G
local Rules = require("randomforge/equipment/quality_rules")

local function pack(...)
    return { n = select("#", ...), ... }
end

-- Shared, module-scope stack of active DoBuild frames. Every call pushes one,
-- including calls for recipes that are not adopted, so a nested craft (even
-- from another builder or player) cannot leave the enclosing frame visible to
-- its products. Kept here rather than per builder on purpose.
local frames = {}

-- Single optional announcement sink. Replacing it never stacks listeners.
local announcement_sink = nil
local ledger_sink

function M.SetLedgerSink(fn)
    ledger_sink = fn
end

local function valid_entity(value)
    return type(value) == "table" and type(value.IsValid) == "function" and value:IsValid() == true
end

-- nil clears the sink; any non-function value is rejected without changing the
-- active sink. The setter is idempotent replacement, not additive.
function M.SetAnnouncementSink(fn)
    if fn ~= nil and type(fn) ~= "function" then
        return false
    end
    announcement_sink = fn
    return true
end

-- Snapshot the forge-history record captured at this exact assignment. The
-- record is authoritative for forger/day and is read here (never at sink
-- delivery time), so a later rename or day change cannot rewrite the event.
-- Missing or malformed fields stay nil; the display layer decides.
local function announcement_snapshot(history)
    if type(history) ~= "table" then
        return {}
    end
    local record = history.record
    if type(record) ~= "table" then
        return {}
    end
    local forger = record.forger
    if type(forger) ~= "string" then
        forger = nil
    end
    local day = record.day
    if type(day) ~= "number" or day < 1 or day > 2147483647 or day % 1 ~= 0 then
        day = nil
    end
    return { forger = forger, day = day }
end

-- Queue the immutable plain-table result for one already-assigned product.
-- Only quality 8 ("逆天") products qualify. The item entity is retained
-- frame-locally only so removal before submission can cancel the event; it is
-- never given to the sink.
local function register_candidate(ctx, item, identity, recipe)
    local record = identity.record
    if type(record) ~= "table" or record.quality ~= 8 then
        return
    end
    local strength = record.strength
    if type(strength) ~= "number" or strength % 1 ~= 0 or strength < 0 or strength > 10 then
        return
    end
    local prefab = item.prefab
    if type(prefab) ~= "string" and recipe ~= nil then
        prefab = recipe.product
    end
    if type(prefab) ~= "string" then
        return
    end
    if ctx.candidate_items == nil then
        ctx.candidate_items = {}
    end
    if ctx.candidate_items[item] then
        return
    end
    -- Keep each item's actual immutable history, including when another mod
    -- changes the player's display name during a multi-product build.
    local terminal = record.terminal_forge == true
    local snapshot = not terminal and announcement_snapshot(item.components.rf_history) or {}
    local world_state = G.TheWorld and G.TheWorld.state
    if ctx.candidates == nil then
        ctx.candidates = {}
    end
    if ctx.candidate_entities == nil then
        ctx.candidate_entities = {}
    end
    ctx.candidate_items[item] = true
    local index = #ctx.candidates + 1
    ctx.candidates[index] = {
        prefab = prefab,
        quality = 8,
        strength = strength,
        forger = snapshot.forger,
        day = snapshot.day,
        season = not terminal and world_state and world_state.season or nil,
        terminal = terminal or nil,
    }
    ctx.candidate_entities[index] = item
end

local function collect_candidate(ctx, item, identity, recipe)
    if announcement_sink == nil then
        return
    end
    register_candidate(ctx, item, identity, recipe)
end

function M.CompleteTerminal(_, item, recipe)
    local identity = item.components.rf_identity
    local history = item.components.rf_history
    if history ~= nil then
        history:Publish()
    end
    if announcement_sink ~= nil then
        local event = {}
        register_candidate(event, item, identity, recipe)
        if event.candidates ~= nil then
            announcement_sink(event.candidates[1])
        end
    end
end

-- Assign is the single assignment entry point used by the builditem listener
-- and by the extra products observed during DoBuild. AssignCrafted is already
-- idempotent, so the first item may safely be seen twice. An optional frame
-- ctx is only an annotation path: assignment itself never depends on it.
local function assign_item(ctx, player, item, recipe)
    if item == nil or type(item.IsValid) ~= "function" or not item:IsValid() then
        return false
    end
    if item.prefab == "lighter" and (player == nil or player.prefab ~= "willow") then
        return false
    end
    local components = item.components
    local identity = type(components) == "table" and components.rf_identity or nil
    if identity == nil or not identity:AssignCrafted(recipe) then
        return false
    end
    local history = components.rf_history
    if history ~= nil and type(history.Capture) == "function" then
        history:Capture(player)
    end
    -- Announcement bookkeeping is strictly best-effort: it must never add an
    -- error path to a successful assignment or change its return value.
    if ctx ~= nil and announcement_sink ~= nil then
        pcall(collect_candidate, ctx, item, identity, recipe)
    end
    if ctx ~= nil and ledger_sink ~= nil then
        ctx.ledger_items = ctx.ledger_items or {}
        ctx.ledger_items[#ctx.ledger_items + 1] = item
    end
    return true
end

function M.Assign(player, item, recipe)
    -- Announcement attribution requires all of: the innermost active frame,
    -- the frame's own builder/player, the same recipe object, and an item the
    -- native SpawnPrefab wrapper observed. Anything else still uses the
    -- existing assignment behavior but is not announced.
    local ctx = frames[#frames]
    if
        ctx ~= nil
        and ctx.active
        and ctx.builder ~= nil
        and ctx.builder.inst == player
        and ctx.recipe ~= nil
        and ctx.recipe == recipe
        and ctx.seen ~= nil
        and ctx.seen[item] == true
    then
        return assign_item(ctx, player, item, recipe)
    end
    return assign_item(nil, player, item, recipe)
end

local function target_recipe(recname)
    local get = G.GetValidRecipe
    local recipe
    if get ~= nil then
        recipe = get(recname)
    else
        recipe = G.AllRecipes and G.AllRecipes[recname]
    end
    if type(recipe) ~= "table" then
        return nil
    end
    -- The probe reuses the same whitelist/name/product/manufactured/
    -- deconstruction/upgrade checks as the identity assignment.
    if not Rules.IsCraft({ prefab = recipe.product }, recipe) then
        return nil
    end
    return recipe
end

function M.InstallBuilder(builder, native_do_build)
    if type(builder) ~= "table" or type(builder.DoBuild) ~= "function" or type(native_do_build) ~= "function" then
        return false
    end
    if G.TheWorld == nil or not G.TheWorld.ismastersim then
        return false
    end

    -- AddComponentPostInit can run more than once in a reloaded environment.
    -- Never place a second hook over an existing one.
    if builder._rf_crafting_hook ~= nil then
        return builder._rf_crafting_hook.native == native_do_build
    end

    local previous = builder.DoBuild
    local getinfo = G.debug and G.debug.getinfo
    local hook = { native = native_do_build }

    local function begin_context(self, recipe)
        local ctx = {
            active = true,
            items = {},
            seen = {},
            recipe = recipe,
            builder = self,
        }
        frames[#frames + 1] = ctx
        -- Only an adopted recipe installs a temporary SpawnPrefab wrapper.
        -- Unsupported recipes still get the frame above for occlusion.
        if recipe ~= nil then
            local previous_spawn = G.SpawnPrefab
            local function wrapper(name, ...)
                local results = pack(previous_spawn(name, ...))
                local returned = results[1]
                -- Capture only while this frame is the innermost active one
                -- and the spawn came directly from the audited native DoBuild.
                if ctx.active and frames[#frames] == ctx and getinfo ~= nil and name == ctx.recipe.product then
                    local info = getinfo(2, "f")
                    if
                        info ~= nil
                        and info.func == native_do_build
                        and valid_entity(returned)
                        and not ctx.seen[returned]
                    then
                        ctx.seen[returned] = true
                        ctx.items[#ctx.items + 1] = returned
                    end
                end
                return unpack(results, 1, results.n)
            end
            ctx.previous = previous_spawn
            ctx.wrapper = wrapper
            G.SpawnPrefab = wrapper
        end
        return ctx
    end

    local function pop_context(ctx)
        local index = #frames
        while index > 0 do
            if frames[index] == ctx then
                table.remove(frames, index)
                return
            end
            index = index - 1
        end
    end

    -- Restores the native SpawnPrefab wrapper and releases the captured
    -- entities. The frame keeps its recipe/builder identity and any
    -- announcement candidates so the success path can assign the extra
    -- products without depending on the (already popped) frame stack.
    local function end_context(ctx)
        local items = ctx.items
        ctx.active = false
        ctx.items = nil
        ctx.seen = nil
        if ctx.wrapper ~= nil and G.SpawnPrefab == ctx.wrapper then
            G.SpawnPrefab = ctx.previous
        end
        -- A retained wrapper from another mod still delegates through its
        -- captured previous_spawn local, but can never collect again.
        ctx.previous = nil
        ctx.wrapper = nil
        return items or {}
    end

    -- Deliver the queued immutable snapshots. The frame is already popped and
    -- SpawnPrefab restored, so a failing sink cannot affect the native call,
    -- the RNG draws, the materials, or the returned values. Only one short
    -- diagnostic is printed per submission batch.
    local function submit(ctx)
        if ledger_sink ~= nil then
            for _, item in ipairs(ctx.ledger_items or {}) do
                if valid_entity(item) then
                    local ok, reason = pcall(ledger_sink, item)
                    if not ok then
                        print("[Wyrdsmith] forge ledger submission: " .. tostring(reason))
                    end
                end
            end
        end
        local candidates = ctx.candidates
        local entities = ctx.candidate_entities
        ctx.candidates = nil
        ctx.candidate_entities = nil
        ctx.candidate_items = nil
        local sink = announcement_sink
        if sink == nil or candidates == nil then
            return
        end
        local reported = false
        for index = 1, #candidates do
            local item = entities ~= nil and entities[index] or nil
            local valid_ok, valid = pcall(valid_entity, item)
            if valid_ok and valid then
                local ok, err = pcall(sink, candidates[index])
                if not ok and not reported then
                    reported = true
                    if type(print) == "function" then
                        pcall(function()
                            print("[RandomForge] announcement sink error: " .. tostring(err))
                        end)
                    end
                end
            end
        end
    end

    local function wrapped(self, recname, ...)
        local recipe = target_recipe(recname)
        local ctx = begin_context(self, recipe)
        local packed = pack(pcall(previous, self, recname, ...))
        -- Release the frame on every path: true, false/nil, or raised error.
        pop_context(ctx)
        local items = end_context(ctx)

        if not packed[1] then
            -- Preserve the original error object, not a stringified copy.
            error(packed[2], 0)
        end

        if recipe ~= nil and packed.n >= 2 and packed[2] == true then
            for i = 1, #items do
                assign_item(ctx, self.inst, items[i], recipe)
            end
            submit(ctx)
        end
        return unpack(packed, 2, packed.n)
    end

    hook.wrapper = wrapped
    builder.DoBuild = wrapped
    builder._rf_crafting_hook = hook
    return true
end

return M
