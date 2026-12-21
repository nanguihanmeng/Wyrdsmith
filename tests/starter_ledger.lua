package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local install = require("randomforge/history/starter_ledger")
local first = true
local gave = 0
local function make_world(is_server, is_primary)
    return {
        ismastersim = is_server,
        ismastershard = is_primary,
        components = {
            playerspawner = {
                IsPlayersInitialSpawn = function()
                    return first
                end,
            },
        },
        ListenForEvent = function(self, event, callback)
            assert(event == "ms_newplayerspawned")
            self.spawned = callback
        end,
    }
end
local player = {
    components = {
        inventory = {
            GiveItem = function(_, book)
                assert(book.prefab == "rf_forge_ledger")
                gave = gave + 1
            end,
        },
    },
    GetPosition = function() end,
}
function SpawnPrefab(prefab)
    return { prefab = prefab }
end

for _, world in ipairs({ make_world(false, true), make_world(true, false) }) do
    install(world, "rf_forge_ledger")
    assert(world.spawned == nil)
end
local primary = make_world(true, true)
install(primary, "rf_forge_ledger")
primary:spawned(player)
first = false
primary:spawned(player)
assert(gave == 1)
print("RF_STARTER_LEDGER_PASS")
