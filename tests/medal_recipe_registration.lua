local function noop() end

local function check_world_registration(is_dedicated, runs_game_postinit)
    local enabled_mods = { "workshop-1909182187" }
    local workshop_groups = { armor_blue_crystal = enabled_mods[1] }
    local world_callbacks, game_callbacks = {}, {}
    local registration_count = 0
    local strings, tech = {}, {}
    local modules = {
        ["randomforge/language"] = { Configure = noop },
        ["randomforge/crafting/crafting"] = { SetLedgerSink = noop },
        ["randomforge/crafting/lighter_recipe"] = { Register = noop },
        ["randomforge/crafting/wreath_recipe"] = { Register = noop },
        ["randomforge/crafting/terminal_forge"] = { Register = noop },
        ["randomforge/refinement/register_actions"] = noop,
        ["randomforge/history/boss_history"] = { InstallWorld = noop },
        ["randomforge/history/boss_catalog"] = { profiles = {} },
        ["randomforge/history/ledger_book"] = { Register = noop },
        ["randomforge/presentation/display_state"] = { Init = noop, Reset = noop },
        ["randomforge/presentation/announcements"] = { Init = noop },
        ["randomforge/equipment/quality_rules"] = { supported = {} },
        ["randomforge/compat/workshop_equipment"] = {
            Register = function(mods)
                assert(mods == enabled_mods)
                return {}, workshop_groups
            end,
            InstallExpansion = noop,
        },
        ["randomforge/compat/medal_terminal_forge"] = {
            Register = function(add_recipe, ingredient, recipe_tech, recipe_strings, groups)
                assert(add_recipe == noop and ingredient == noop)
                assert(recipe_tech == tech and recipe_strings == strings and groups == workshop_groups)
                registration_count = registration_count + 1
            end,
        },
    }
    local env = setmetatable({
        GLOBAL = {
            require = function(name)
                return modules[name] or {}
            end,
            ipairs = ipairs,
            pairs = pairs,
            Ingredient = noop,
            STRINGS = strings,
            TECH = { VAULT_REFINE_ONE = tech },
            TheNet = {
                IsDedicated = function()
                    return is_dedicated
                end,
            },
            KnownModIndex = {
                GetModsToLoad = function()
                    return enabled_mods
                end,
            },
        },
        AddGamePostInit = function(callback)
            game_callbacks[#game_callbacks + 1] = callback
        end,
        AddPrefabPostInit = function(prefab, callback)
            if prefab == "world" then
                world_callbacks[#world_callbacks + 1] = callback
            end
        end,
        AddRecipe2 = noop,
        AddPlayerPostInit = noop,
        AddComponentPostInit = noop,
        AddClassPostConstruct = noop,
        Asset = noop,
    }, { __index = _G })

    setfenv(assert(loadfile("wyrdsmith/modmain.lua")), env)()
    if runs_game_postinit then
        for _, callback in ipairs(game_callbacks) do
            callback()
        end
    end
    assert(registration_count == 0, "Medal recipes must wait for original mod recipes to load")
    for _, callback in ipairs(world_callbacks) do
        callback()
    end
    assert(registration_count == 1, "World initialization must register Medal recipes even without GamePostInit")
end

check_world_registration(false, false)
check_world_registration(false, true)
check_world_registration(true, true)
print("Medal recipe registration runs once during world initialization in each mod activation mode.")
