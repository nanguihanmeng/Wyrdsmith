local Rules = require("randomforge/equipment/quality_rules")
local Language = require("randomforge/language")
local Transport = require("randomforge/history/ledger_transport")
local StarterLedger = require("randomforge/history/starter_ledger")

local M = {
    prefab = "rf_forge_ledger",
    atlas = "images/rf_forge_ledger_ui.xml",
}

function M.Register(api, workshop)
    if type(api.AddRecipe2) ~= "function" then
        return
    end
    local catalog = { items = {}, by_prefab = {} }
    for prefab in pairs(Rules.supported) do
        local entry = { prefab = prefab, kind = Rules.Adapter(prefab), group = workshop[prefab] or "" }
        catalog.items[#catalog.items + 1] = entry
        catalog.by_prefab[prefab] = entry
    end
    table.sort(catalog.items, function(a, b)
        if a.group ~= b.group then
            return a.group < b.group
        end
        if (a.kind == "fixed_armor") ~= (b.kind == "fixed_armor") then
            return a.kind ~= "fixed_armor"
        end
        return a.prefab < b.prefab
    end)
    STRINGS.NAMES.RF_FORGE_LEDGER = Language.Text("现世神兵录", "The Forge Ledger")
    STRINGS.RECIPE_DESC.RF_FORGE_LEDGER = Language.Text(
        "翻一翻，看看这个世界打出过哪些好装备。",
        "See the finest gear this world has forged."
    )
    api.RegisterInventoryItemAtlas("images/inventoryimages/rf_forge_ledger.xml", "rf_forge_ledger.tex")
    api.AddRecipe2(
        M.prefab,
        {
            Ingredient("papyrus", 2),
            Ingredient("featherpencil", 1),
            Ingredient("goldnugget", 1),
        },
        TECH.SCIENCE_ONE,
        {
            atlas = "images/inventoryimages/rf_forge_ledger.xml",
            image = "rf_forge_ledger.tex",
        },
        { "TOOLS" }
    )
    local open = Transport.Install(api, catalog)
    api.AddPrefabPostInit("world", function(world)
        StarterLedger(world, M.prefab)
    end)
    local action = api.AddAction("RF_OPEN_FORGE_LEDGER", Language.Text("翻阅", "Browse"), function(act)
        return open(act.doer, act.invobject)
    end)
    api.AddComponentAction("INVENTORY", "inventoryitem", function(item, doer, actions, right)
        if
            item.prefab == M.prefab
            and not doer:HasTag("playerghost")
            and (right or right == nil and doer.replica.inventory:GetActiveItem() == nil)
        then
            actions[#actions + 1] = action
        end
    end)
    api.AddStategraphActionHandler("wilson", ActionHandler(action, "doshortaction"))
    api.AddStategraphActionHandler("wilson_client", ActionHandler(action, "doshortaction"))
end

return M
