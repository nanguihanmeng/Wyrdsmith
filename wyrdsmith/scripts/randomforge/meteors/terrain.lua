local Terrain = {}

local TILE_FAMILIES = {
    ROCKY = "rocky",
    GRASS = "grass",
    SAVANNA = "savanna",
    FOREST = "forest",
    DECIDUOUS = "birch",
    MARSH = "marsh",
    METEOR = "lunar",
    PEBBLEBEACH = "lunar",
    METEORCOAST_NOISE = "lunar",
    METEORMINE_NOISE = "lunar",
}

local SHIPWRECKED_LAND = {
    BEACH = { "mosaic", "沙滩" },
    MEADOW = { "grass", "海岛草地" },
    JUNGLE = { "forest", "丛林" },
    MAGMAFIELD = { "rocky", "岩浆地" },
    TIDALMARSH = { "marsh", "潮汐沼泽" },
    SWAMP = { "marsh", "沼泽" },
}

function Terrain.RegionName(family, region)
    local entry = SHIPWRECKED_LAND[region]
    if entry ~= nil and entry[1] == family then
        return entry[2]
    end
end

local function InTask(id, task)
    return id == task or type(id) == "string" and id:sub(1, #task + 1) == task .. ":"
end

function Terrain.Classify(tile, node, tiles, shipwrecked)
    if tile == nil then
        return
    end
    if shipwrecked then
        for name, entry in pairs(SHIPWRECKED_LAND) do
            if tile == tiles[name] then
                return entry[1], name
            end
        end
    end
    if tile == tiles.DIRT or tile == tiles.DESERT_DIRT then
        if InTask(node, "Badlands") then
            return "dragonfly"
        end
        if InTask(node, "Lightning Bluff") then
            return "oasis"
        end
        if tile == tiles.DIRT then
            return "mosaic"
        end
        return
    end
    for name, family in pairs(TILE_FAMILIES) do
        if tile == tiles[name] then
            return family
        end
    end
end

local IGNORE = { "INLIMBO", "FX", "DECOR" }
local SEARCH_RADIUS = 3
local STAND_DISTANCE = 2
local RING = {
    { 1, 0 },
    { 0.707, 0.707 },
    { 0, 1 },
    { -0.707, 0.707 },
    { -1, 0 },
    { -0.707, -0.707 },
    { 0, -1 },
    {
        0.707,
        -0.707,
    },
}

local function ClearGround(map, x, z, radius, ignored)
    if
        not map:IsLandTileAtPoint(x, 0, z)
        or not map:IsPassableAtPoint(x, 0, z, false, true)
        or map:IsPointNearHole(Vector3(x, 0, z), radius)
    then
        return false
    end
    for _, ent in ipairs(TheSim:FindEntities(x, 0, z, radius + SEARCH_RADIUS, nil, IGNORE)) do
        if ent ~= ignored then
            local clearance = ent:GetPhysicsRadius(0)
            local separation = ent:HasAnyTag("player", "structure") and radius + 1 or radius
            if ent:GetDistanceSqToPoint(x, 0, z) < (clearance + separation) ^ 2 then
                return false
            end
        end
    end
    return true
end

local function OnRoad(map, x, z)
    return GROUND_ROADWAYS[map:GetTileAtPoint(x, 0, z)] or RoadManager ~= nil and RoadManager:IsOnRoad(x, 0, z)
end

function Terrain.IsSafe(map, x, z, ignored)
    if not ClearGround(map, x, z, 1.45, ignored) or OnRoad(map, x, z) then
        return false
    end
    local open = 0
    for _, offset in ipairs(RING) do
        local sx, sz = x + STAND_DISTANCE * offset[1], z + STAND_DISTANCE * offset[2]
        if OnRoad(map, sx, sz) then
            return false
        end
        if ClearGround(map, sx, sz, 0.45, ignored) then
            open = open + 1
        end
    end
    return open >= 5
end

function Terrain.FindDropPoint(map, x, z, rock)
    for _, distance in ipairs({ 1.2, 1.6, 2, 2.5, 3, 4 }) do
        for _, offset in ipairs(RING) do
            local sx, sz = x + distance * offset[1], z + distance * offset[2]
            if ClearGround(map, sx, sz, 0.15, rock) then
                return sx, sz
            end
        end
    end
    if ClearGround(map, x, z, 0.15, rock) then
        return x, z
    end
end

function Terrain.ClassifyAtPoint(map, x, z, shipwrecked)
    local tile = map:GetTileAtPoint(x, 0, z)
    local node = (tile == WORLD_TILES.DIRT or tile == WORLD_TILES.DESERT_DIRT) and map:GetTopologyIDAtPoint(x, 0, z)
        or nil
    return Terrain.Classify(tile, node, WORLD_TILES, shipwrecked)
end

function Terrain.FindLanding(map, shipwrecked)
    local width, height = map:GetSize()
    local families = {}
    for cell = 0, width * height - 1 do
        local tx, tz = cell % width, math.floor(cell / width)
        local x, z = (tx + 0.5 - width / 2) * TILE_SCALE, (tz + 0.5 - height / 2) * TILE_SCALE
        local tile = map:GetTile(tx, tz)
        local node = (tile == WORLD_TILES.DIRT or tile == WORLD_TILES.DESERT_DIRT) and map:GetTopologyIDAtPoint(x, 0, z)
            or nil
        local family = Terrain.Classify(tile, node, WORLD_TILES, shipwrecked)
        if family ~= nil then
            local cells = families[family]
            if cells == nil then
                cells = {}
                families[family] = cells
            end
            cells[#cells + 1] = cell
        end
    end

    local candidates = {}
    for family, cells in pairs(families) do
        -- Draw without replacement so the first safe cell is uniform within its family.
        for remaining = #cells, 1, -1 do
            local index = math.random(remaining)
            local cell = cells[index]
            cells[index] = cells[remaining]
            local x = (cell % width + 0.5 - width / 2) * TILE_SCALE
            local z = (math.floor(cell / width) + 0.5 - height / 2) * TILE_SCALE
            local verified, region = Terrain.ClassifyAtPoint(map, x, z, shipwrecked)
            if verified == family and Terrain.IsSafe(map, x, z) then
                candidates[#candidates + 1] = { x = x, z = z, family = family, region = region }
                break
            end
        end
    end
    if #candidates > 0 then
        return candidates[math.random(#candidates)]
    end
end

return Terrain
