local MeteorRules = {}

MeteorRules.MaxActive = 3
MeteorRules.RequiredHits = 20
MeteorRules.OreCount = 3

local mining_tools = {
    multitool_axe_pickaxe = true,
    pickaxe_lunarplant = true,
}

function MeteorRules.IsScheduledDay(day)
    return day >= 21 and (day - 21) % 20 == 0
end

function MeteorRules.CanMineWith(prefab)
    return mining_tools[prefab] == true
end

function MeteorRules.StageForHits(hits)
    if hits >= MeteorRules.RequiredHits then
        return "break"
    elseif hits >= 15 then
        return "low"
    elseif hits >= 8 then
        return "med"
    end
    return "full"
end

function MeteorRules.QualityForRoll(roll)
    assert(type(roll) == "number" and roll % 1 == 0 and roll >= 1 and roll <= 100)
    if roll <= 45 then
        return 1
    elseif roll <= 80 then
        return 2
    end
    return 3
end

function MeteorRules.RollLoot(random)
    local loot = {}
    random = random or math.random
    for i = 1, MeteorRules.OreCount do
        loot[i] = MeteorRules.QualityForRoll(random(100))
    end
    return loot
end

function MeteorRules.LoadLoot(data)
    local loot = data.loot
    if type(loot) == "table" and (#loot == MeteorRules.OreCount or #loot == 1) then
        local result = {}
        for i, quality in ipairs(loot) do
            if quality ~= 1 and quality ~= 2 and quality ~= 3 then
                return nil
            end
            result[i] = quality
        end
        if #result == #loot then
            return result
        end
    elseif loot == nil and (data.quality == 1 or data.quality == 2 or data.quality == 3) then
        return { data.quality }
    end
end

return MeteorRules
