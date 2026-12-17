package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local Tables = require("randomforge/history/ledger_tables")
local Pool = require("randomforge/history/ledger_pool")
local Rules = require("randomforge/equipment/quality_rules")
local History = require("randomforge/history/history_data")
local assert = assert

local function row(id, q, s, day, order, time)
    return assert(Tables.Row(id, q, s, "Smith", day, order or day, time or 0))
end

local a = {}
for number = 1, 12 do
    Tables.Admit(a, row("1-" .. number, 2, 0, number))
end
assert(#a == 10 and a[10].day == 10)
assert(not Tables.Admit(a, row("1-2", 2, 0, 2)))
assert(Tables.Admit(a, row("2-1", 8, 10, 20)))
assert(a[1].id == "2-1" and a[10].day == 9)
assert(not Tables.Admit(a, row("1-14", 1, 9, 1)))
local b = {}
assert(Tables.Admit(b, row("2-2", 7, 8, 4, 19, 0.5)))
assert(Tables.Admit(b, row("1-3", 7, 8, 4, 19, 0.25)))
assert(Tables.Admit(b, row("1-4", 7, 8, 3, 20, 0.9)))
assert(b[1].id == "1-4" and b[2].id == "1-3")
assert(Tables.ReadRows({ b[1], b[2], b[3], {}, b[3] })[3].id == "2-2")
assert(Tables.Board("spear_wathgrithr_lightning_charged") == "spear_wathgrithr_lightning")
assert(Tables.Board("armor_lunarplant_husk") == "armor_lunarplant")
assert(Tables.NextPublication(20, 0, 26) == nil)
assert(Tables.NextPublication(20, 0, 27) == 27)
assert(Tables.NextPublication(20, 27, 33) == nil)
assert(Tables.NextPublication(20, 27, 42) == 41)
assert(Tables.NextPublication(20, 41, 41) == nil)
assert(Tables.Row("no space", 8, 10, "Smith", 1, 1, 0) == nil)
assert(Tables.Row("2-5", 8, 10, "Smith", 1, 1, 0 / 0) == nil)
assert(Tables.SameRanking(nil, {}))
assert(Tables.SameRanking(b, Tables.ReadRows(b)))
assert(not Tables.SameRanking(b, { b[2], b[1], b[3] }))
assert(not Tables.SameRanking(b, { b[1] }))
local updates = Tables.ReadUpdates({ spear = true, armorwood = false, ["bad key"] = true })
assert(updates.spear and not updates.armorwood and not updates["bad key"])
local author = Tables.Row("1-99", 8, 10, "Smith", 3, 3, 0.2, "KU_owner")
local own_view = Tables.View({ author }, "KU_owner")
assert(own_view[1].mine and own_view[1].forger_id == nil and own_view[1].id == nil)
assert(not Tables.View({ author }, "KU_same_name")[1].mine)
assert(Tables.ReadView(own_view)[1].mine)
local original_history = History.New("Smith", 3)
original_history.forger_id = "KU_owner"
local copied = History.AddKill(original_history, "deerclops")
assert(copied.forger_id == original_history.forger_id)
local pool = {}
for i = 1, 12 do
    Pool.Admit(pool, row("top-" .. i, 8, 10, i))
end
Pool.Admit(pool, row("old-1", 1, 0, 1))
assert(#pool["8:10"] == 10 and #Pool.Top(pool) == 10 and Pool.Top(pool)[1].quality == 8)
local curve = Pool.Curve()
local original = Rules.Multiplier
local published = Pool.Top(pool)
Rules.Multiplier = function(q, s)
    return q == 1 and 5 or original(q, s)
end
local reloaded = Pool.Read({ spear = pool })
assert(curve ~= Pool.Curve())
assert(Pool.Top(reloaded.spear)[1].id == "old-1" and Pool.Top(reloaded.spear)[1].score == 5)
function Class(init)
    local methods = {}
    return setmetatable(methods, {
        __call = function(_, world)
            local ledger = setmetatable({}, { __index = methods })
            init(ledger, world)
            return ledger
        end,
    })
end
local Ledger = require("components/rf_forge_ledger")
local restored = Ledger({ ismastershard = true, state = { cycles = 7 } })
restored:OnLoad({ schema = 2, curve = curve, archive = { spear = pool }, published = { spear = published } })
assert(restored.published.spear[1].id == "old-1" and restored.updates.spear)
Rules.Multiplier = original

local Terminal = require("randomforge/crafting/terminal_forge")
local Workshop = require("randomforge/compat/workshop_equipment")
local workshop_prefab = "medal_tentaclespike"
AllRecipes = {
    spear = { name = "spear", product = "spear" },
    [workshop_prefab] = { name = workshop_prefab, product = workshop_prefab },
}
Terminal.Register(function(name, _, _, config)
    AllRecipes[name] = config
    return config
end, function(prefab)
    return prefab
end, {}, { NAMES = {}, RECIPE_DESC = {} })
Workshop.Register({ "workshop-1909182187" })
assert(Terminal.HasRecipe("spear") and not Terminal.HasRecipe(workshop_prefab))

TheShard = {
    GetShardId = function()
        return "1"
    end,
}
local function legacy_item(prefab, q, s, forger)
    local identity = { quality = q, strength = s, ledger_checked = true }
    local history = History.New(forger, 1)
    return {
        prefab = prefab,
        components = {
            rf_identity = {
                record = identity,
                IsQuarantined = function()
                    return false
                end,
            },
            rf_history = { record = history },
        },
    },
        identity,
        history
end

local ledger = Ledger({ ismastershard = true, state = { cycles = 7 } })
local old, identity, history = legacy_item(workshop_prefab, 8, 10)
history.day = nil
assert(not ledger:Record(old, true) and ledger.serial == 0 and identity.ledger_id == nil)
history.day = 1
history.forger_id = "KU_owner"
assert(ledger:Record(old, true) and ledger.serial == 1 and identity.ledger_id ~= nil)
assert(not ledger:Record(old, true) and ledger.serial == 1)
local unnamed = ledger.candidates[workshop_prefab][1]
local unnamed_view = Tables.ReadView(Tables.View({ unnamed }, "KU_owner"))
assert(unnamed_view[1].forger == nil and unnamed_view[1].mine)

local failed, failed_identity, failed_history = legacy_item("spear", 7, 8, "Smith")
failed_identity.ledger_checked = nil
failed_history.forger = false
assert(not ledger:Record(failed, true) and ledger.serial == 1 and failed_identity.ledger_checked == nil)
failed_history.forger = "Smith"
assert(ledger:Record(failed, true) and ledger.serial == 2)
local ambiguous = legacy_item("spear", 8, 10, "Smith")
assert(not ledger:Record(ambiguous, true) and ledger.serial == 2)

for _, damaged in ipairs({ 17, { false } }) do
    restored:OnLoad({
        schema = 2,
        curve = "older-curve",
        archive = { spear = { ["8:10"] = { author } } },
        published = { spear = damaged },
    })
    assert(restored.published.spear[1].id == author.id and restored.updates.spear)
end

local HistoryState = require("randomforge/history/history_state")
local payload_status
json = {
    encode = function(payload)
        assert(payload.record == nil)
        payload_status = payload.status
        return "payload"
    end,
}
local invalid_history = History.New("Smith", 1)
invalid_history.forger_id = false
HistoryState.Publish({
    _rf_history_entity = {
        IsValid = function()
            return true
        end,
        _payload = {
            value = function()
                return "payload"
            end,
        },
    },
}, invalid_history, "known")
assert(payload_status == "unavailable")
print("RF_LEDGER_RULES_PASS")
