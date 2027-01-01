local M = {}
local Rules = require("randomforge/equipment/quality_rules")
local Language = require("randomforge/language")
local prefix = "rf_ultimate_"
M.station_tag = "rf_sanctum_station"
local default_cost = {
    { "alterguardianhatshard", 1 },
    { "minotaurhorn", 1 },
    { "thurible", 1 },
    { "purebrilliance", 13 },
    { "horrorfuel", 13 },
    { "nightmarefuel", 666 },
}
local entries = {}
local blueprints = {
    armordreadstone = true,
    dreadstonehat = true,
    armorwagpunk = true,
    wagpunkhat = true,
    trident = true,
    armor_medal_obsidian = true,
    armor_blue_crystal = true,
}

local pending = {}
local denied = {}

local function pack(...)
    return { n = select("#", ...), ... }
end

local function recipe_name(recipe)
    return type(recipe) == "table" and recipe.name or recipe
end

local function has_full_cost(inventory, cost)
    for _, row in ipairs(cost) do
        if not inventory:Has(row[1], row[2], true) then
            return false
        end
    end
    return true
end

function M.CanUse(player, station)
    return TheWorld.ismastersim
        and player:IsValid()
        and station ~= nil
        and station.prefab == "vault_refiner_pedestal"
        and station:IsValid()
        and station:HasTag("prototyper")
        and not station:IsInLimbo()
        and station.components.prototyper ~= nil
        and station.components.prototyper:CanUsePrototyper(player)
        and player:IsNear(station, TUNING.RESEARCH_MACHINE_DIST)
end

function M.Register(add_recipe, ingredient, tech, strings, supported, cost)
    cost = cost or default_cost
    local prefabs, recipes = {}, {}
    for prefab in pairs(supported or Rules.supported) do
        local original = AllRecipes[Rules.CraftingRecipeName(prefab)]
        if entries[prefix .. prefab] == nil and Rules.IsCraft({ prefab = prefab }, original) then
            prefabs[#prefabs + 1] = prefab
            recipes[prefab] = original
        end
    end
    table.sort(prefabs)
    for _, prefab in ipairs(prefabs) do
        local original = recipes[prefab]
        local alias = prefix .. prefab
        local ingredients = {}
        for _, row in ipairs(cost) do
            ingredients[#ingredients + 1] = ingredient(row[1], row[2])
        end
        local name = strings.NAMES[string.upper(original.nameoverride or prefab)] or prefab
        strings.NAMES[string.upper(alias)] = Language.Text("终局铸造·", "Ultimate Forge: ") .. name
        strings.RECIPE_DESC[string.upper(alias)] = Language.Text(
            "在圣殿锻台铸造一件逆天·强度 10 装备。",
            "Forge Transcendent gear with Strength 10 at a Sanctum Refinery."
        )
        local recipe = add_recipe(alias, ingredients, tech, {
            product = prefab,
            nounlock = true,
            station_tag = M.station_tag,
            image = original.image,
            atlas = original.atlas,
            builder_tag = original.builder_tag,
            builder_skill = original.builder_skill,
            no_builder_tag = original.no_builder_tag,
            no_builder_skill = original.no_builder_skill,
            sg_state = original.sg_state,
            canbuild = function(recipe, player, _, _, station)
                return M.CanUse(player, station) and M.CanCraft(player.components.builder, recipe)
            end,
        })
        entries[alias] = { recipe = recipe, cost = cost }
    end
end

function M.HasRecipe(prefab)
    return entries[prefix .. prefab] ~= nil
end

function M.CanCraft(builder, recipe)
    if
        not builder:CanLearn(recipe.name)
        or (blueprints[recipe.product] and not builder:KnowsRecipe(recipe.product, true))
    then
        return false
    end
    if recipe.product == "lighter" then
        return builder.inst.prefab == "willow"
    end
    if recipe.product == "woodcarvedhat" then
        local player = builder.inst
        local inventory = player.components.inventory or player.replica.inventory
        return inventory:Has("lucy", 1, true)
    end
    return true
end

function M.InstallReplica(builder)
    local previous = builder.HasIngredients
    builder.HasIngredients = function(self, recipe)
        local entry = entries[recipe_name(recipe)]
        if entry == nil or self.inst.components.builder ~= nil then
            return previous(self, recipe)
        end
        local station = self:GetCurrentPrototyper()
        return station ~= nil
            and station:HasTag(M.station_tag)
            and not self:IsFreeBuildMode()
            and M.CanCraft(self, entry.recipe)
            and has_full_cost(self.inst.replica.inventory, entry.cost)
    end
end

function M.InstallIngredientWidget(widget)
    local previous = widget.SetRecipe
    widget.SetRecipe = function(self, recipe, ...)
        local builder = self.owner.replica.builder
        if builder == nil or entries[recipe_name(recipe)] == nil then
            return previous(self, recipe, ...)
        end
        -- Native ingredient widgets share the builder discount getter.
        local original = rawget(builder, "IngredientMod")
        builder.IngredientMod = function()
            return 1
        end
        local result = pack(pcall(previous, self, recipe, ...))
        builder.IngredientMod = original
        if not result[1] then
            error(result[2], 0)
        end
        return unpack(result, 2, result.n)
    end
    if entries[recipe_name(widget.recipe)] ~= nil then
        widget:SetRecipe(widget.recipe)
    end
end

local function is_recipe(recipe, name, entry)
    if
        recipe == nil
        or recipe ~= entry.recipe
        or recipe.name ~= name
        or type(recipe.product) ~= "string"
        or prefix .. recipe.product ~= name
        or not recipe.nounlock
        or recipe.level.VAULT_REFINE ~= 1
        or recipe.station_tag ~= M.station_tag
        or recipe.numtogive ~= 1
        or recipe.manufactured
        or recipe.placer
        or recipe.override_numtogive_fn
        or recipe.getlimitedrecipecount
        or next(recipe.character_ingredients)
        or next(recipe.tech_ingredients)
        or #recipe.ingredients ~= #entry.cost
    then
        return false
    end
    local amounts = {}
    for _, item in ipairs(recipe.ingredients) do
        if type(item) ~= "table" or type(item.type) ~= "string" or amounts[item.type] ~= nil then
            return false
        end
        amounts[item.type] = item.amount
    end
    for _, row in ipairs(entry.cost) do
        if amounts[row[1]] ~= row[2] then
            return false
        end
    end
    return true
end

local function select_materials(inventory, cost)
    local materials = {}
    for _, row in ipairs(cost) do
        local name, amount = row[1], row[2]
        local selected = inventory:GetCraftingIngredient(name, amount)
        local total = 0
        for _, count in pairs(selected) do
            total = total + count
        end
        if total ~= amount then
            return nil
        end
        materials[name] = selected
    end
    return materials
end

local function stack_size(item)
    local stackable = item.components.stackable
    return stackable ~= nil and stackable:StackSize() or 1
end

local function debit(builder, remove, alias, reserved, cost)
    local player = builder.inst
    local inventory = player.components.inventory
    local ok, reason = pcall(function()
        for _, row in ipairs(cost) do
            local name, remaining = row[1], row[2]
            while remaining > 0 do
                if not M.CanUse(player, builder.current_prototyper) then
                    error(denied, 0)
                end
                -- Reselect after inventory events. Take intact stacks when possible.
                local source, count = next(inventory:GetCraftingIngredient(name, remaining))
                if source == nil or not source:IsValid() or count <= 0 or count > remaining then
                    error(denied, 0)
                end
                local whole = count == stack_size(source)
                local unit = inventory:RemoveItem(source, whole, true)
                if unit == nil or not unit:IsValid() then
                    error(denied, 0)
                end
                if unit.components.inventoryitem.owner ~= nil then
                    error(denied, 0)
                end
                reserved[#reserved + 1] = unit
                local taken = whole and count or 1
                if unit.prefab ~= name or stack_size(unit) ~= taken then
                    error(denied, 0)
                end
                remaining = remaining - taken
            end
        end
        if not M.CanUse(player, builder.current_prototyper) then
            error(denied, 0)
        end
        -- Keep the native consumeingredients notification, with no second removal.
        remove(builder, {}, alias, false)
    end)
    if not ok then
        if reason ~= denied then
            print("[RandomForge] terminal debit rejected: " .. tostring(reason))
        end
        error(denied, 0)
    end
end

local function refund(player, inventory, reserved)
    local pos = player:GetPosition()
    for _, unit in ipairs(reserved) do
        local returned, failure = pcall(inventory.GiveItem, inventory, unit, nil, pos)
        if not returned then
            if unit:IsValid() and unit.components.inventoryitem.owner == nil then
                unit:ReturnToScene()
                unit.Transform:SetPosition(pos:Get())
            end
            print("[RandomForge] terminal inventory return failed: " .. tostring(failure))
        end
    end
end

local function commit(player, reserved)
    for _, unit in ipairs(reserved) do
        if unit.components.container then
            unit.components.container:DropEverything(player:GetPosition())
        end
        unit:Remove()
    end
end

function M.Prepare(item)
    local previous = item.onPreBuilt
    item.onPreBuilt = function(self, player, materials, recipe, ...)
        local ctx = pending[player]
        if ctx == nil or recipe ~= ctx.recipe or self.prefab ~= recipe.product then
            if previous then
                return previous(self, player, materials, recipe, ...)
            end
            return
        end
        ctx.product = self
        if previous then
            previous(self, player, materials, recipe, ...)
        end
        local id = self.components.rf_identity
        if
            not M.CanUse(player, ctx.builder.current_prototyper)
            or not M.CanCraft(ctx.builder, recipe)
            or not id
            or id:IsAssigned()
            or not id:Set(8, 10, "crafting")
        then
            error(denied, 0)
        end
        id.record.terminal_forge = true
        if not M.CanUse(player, ctx.builder.current_prototyper) then
            error(denied, 0)
        end
        local fresh = select_materials(player.components.inventory, ctx.cost)
        if fresh == nil then
            error(denied, 0)
        end
        for name, selected in pairs(fresh) do
            materials[name] = selected
        end
    end
end

function M.Install(builder, on_success)
    if builder._rf_terminal_build then
        return false
    end
    local previous = builder.DoBuild
    local has = builder.HasIngredients
    local player = builder.inst
    builder._rf_terminal_build = true
    builder.HasIngredients = function(self, requested)
        local name = recipe_name(requested)
        local entry = entries[name]
        if entry == nil then
            return has(self, requested)
        end
        local recipe = GetValidRecipe(name)
        if
            self.freebuildmode
            or not M.CanUse(player, self.current_prototyper)
            or not is_recipe(recipe, name, entry)
            or not M.CanCraft(self, recipe)
        then
            return false
        end
        return has_full_cost(player.components.inventory, entry.cost)
    end
    builder.DoBuild = function(self, recipe_name, ...)
        local entry = entries[recipe_name]
        if entry == nil then
            return previous(self, recipe_name, ...)
        end
        local recipe = GetValidRecipe(recipe_name)
        if
            pending[player]
            or self.freebuildmode
            or self:IsBuildBuffered(recipe_name)
            or not is_recipe(recipe, recipe_name, entry)
            or not M.CanUse(player, self.current_prototyper)
            or not M.CanCraft(self, recipe)
        then
            return false
        end
        local inv = player.components.inventory
        local get, remove = self.GetIngredients, self.RemoveIngredients
        local raw_get, raw_remove = rawget(self, "GetIngredients"), rawget(self, "RemoveIngredients")
        local ctx = { recipe = recipe, builder = self, reserved = {}, cost = entry.cost }
        pending[player] = ctx
        self.GetIngredients = function(cmp, requested)
            if requested ~= recipe_name then
                return get(cmp, requested)
            end
            if
                GetValidRecipe(recipe_name) ~= recipe
                or not is_recipe(recipe, recipe_name, entry)
                or cmp.freebuildmode
                or not M.CanUse(player, cmp.current_prototyper)
            then
                error(denied, 0)
            end
            local selected = select_materials(inv, entry.cost)
            if selected == nil then
                error(denied, 0)
            end
            return selected, false
        end
        self.RemoveIngredients = function(cmp, materials, requested, discounted)
            if requested ~= recipe_name then
                return remove(cmp, materials, requested, discounted)
            end
            if #ctx.reserved ~= 0 or not ctx.product or not ctx.product:IsValid() then
                error(denied, 0)
            end
            return debit(cmp, remove, recipe_name, ctx.reserved, entry.cost)
        end
        local result = pack(pcall(previous, self, recipe_name, ...))
        self.GetIngredients, self.RemoveIngredients = raw_get, raw_remove
        pending[player] = nil
        local product = ctx.product
        if result[1] and result[2] == true and product and product:IsValid() and #ctx.reserved > 0 then
            commit(player, ctx.reserved)
            local ok, reason = pcall(on_success, player, ctx.product, recipe)
            if not ok then
                print("[RandomForge] terminal completion error: " .. tostring(reason))
            end
            return unpack(result, 2, result.n)
        end
        if product and product:IsValid() then
            product:Remove()
        end
        if #ctx.reserved > 0 then
            refund(player, inv, ctx.reserved)
        end
        if not result[1] and result[2] ~= denied then
            error(result[2], 0)
        end
        return false
    end
    return true
end

return M
