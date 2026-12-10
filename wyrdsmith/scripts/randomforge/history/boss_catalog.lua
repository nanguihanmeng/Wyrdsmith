-- Survival bosses, explicit native 756039 endpoints; epic alone is not enough.
local Language = require("randomforge/language")
local M = { profiles = {}, names = {} }
local singles = {
    "deerclops",
    "bearger",
    "moose",
    "dragonfly",
    "antlion",
    "beequeen",
    "toadstool",
    "toadstool_dark",
    "malbatross",
    "crabking",
    "minotaur",
    "stalker_atrium",
    "eyeofterror",
    "mutateddeerclops",
    "mutatedbearger",
    "mutatedwarg",
    "wagboss_robot",
    "worm_boss",
    "alterguardian_phase4_lunarrift",
}
for _, n in ipairs(singles) do
    M.profiles[n] = { id = n, part = n }
    M.names[n] = n
end
for _, n in ipairs({ "daywalker", "daywalker2", "sharkboi" }) do
    M.profiles[n] = { id = n, part = n, minhealth = true }
    M.names[n] = n
end
M.profiles.klaus = { id = "klaus", part = "klaus", klaus = true }
M.names.klaus = "klaus"
M.profiles.alterguardian_phase1_lunarrift =
    { id = "alterguardian_phase1_lunarrift", part = "revenant", minhealth = true, capture = true }
M.names.alterguardian_phase1_lunarrift = "alterguardian_phase1_lunarrift"
for i = 1, 3 do
    M.profiles["alterguardian_phase" .. i] =
        { id = "alterguardian", part = "phase" .. i, nextphase = i < 3 and "alterguardian_phase" .. (i + 1) or nil }
end
M.names.alterguardian = "alterguardian_phase1"
for i = 1, 2 do
    M.profiles["twinofterror" .. i] = { id = "twinsofterror", part = "twin" .. i, cohort = "twins" }
end
M.names.twinsofterror = "双子魔眼"
for _, n in ipairs({ "rook", "knight", "bishop" }) do
    M.profiles["shadow_" .. n] = { id = "shadowchess", part = n, cohort = "chess" }
end
M.names.shadowchess = "暗影棋子"
function M.InitialParts(profile, maximum)
    if profile.id == "alterguardian" then
        return {
            phase1 = TUNING.ALTERGUARDIAN_PHASE1_HEALTH,
            phase2 = TUNING.ALTERGUARDIAN_PHASE2_STARTHEALTH,
            phase3 = TUNING.ALTERGUARDIAN_PHASE3_STARTHEALTH,
        }
    end
    if profile.id == "twinsofterror" then
        return { twin1 = TUNING.TWIN1_HEALTH, twin2 = TUNING.TWIN2_HEALTH }
    end
    if profile.klaus then
        return { klaus1 = maximum, klaus2 = maximum }
    end
    return {}
end
function M.Part(inst, p)
    return p.klaus and (inst:IsUnchained() and "klaus2" or "klaus1") or p.part
end
function M.Final(inst, p)
    return p.nextphase == nil and (not p.klaus or inst:IsUnchained())
end
function M.Name(id)
    if Language.IsEnglish() then
        if id == "twinsofterror" then
            return "Twins of Terror"
        elseif id == "shadowchess" then
            return "Shadow Pieces"
        end
    end
    local key = M.names[id]
    local names = STRINGS and STRINGS.NAMES
    return names and key and names[string.upper(key)] or key or id
end
return M
