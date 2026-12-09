-- ============================================================================
-- P7-02 crafted-exclusive-traits-1.0  (PROPOSAL -- not integrated)
--
-- Pure parameter module for the two approved P7 exclusive traits. No engine
-- globals, no RNG, no strength factor. Quality (q) is the only input.
--
--   Glow(q) -> perhit, cap      ruinshat "crystal echo" cooldown credit
--   Echo(q) -> ratio, cap       wathgrithr_shield "shockwave" ratio + per-hit cap
--
-- Quality index is 1..8 (粗糙..逆天) matching randomforge/equipment/quality_rules.lua M.qualities.
-- Values are the approved P7-01 table, transcribed verbatim; they are not fit.
--
-- Production integration places this file at randomforge/equipment/trait_rules.lua. The
-- single authority for the *marker string* is the produced record's
-- versions.exclusive_traits, which Rules.ValidateRecord compares against
-- randomforge/equipment/quality_rules.M.exclusive_version. M.version here MUST stay equal to that
-- value; the standalone test asserts the equality, and CanApply re-checks the
-- marker against the record before enabling anything.
-- ============================================================================
local M = {}

M.version = "crafted-exclusive-traits-1.0"

-- Shared constants (seconds / tiles / entity count).
M.glow_interval = 0.5 -- minimum spacing between two eligible glow hits
M.echo_seconds = 3 -- pending shockwave lifetime
M.echo_radius = 3 -- shockwave search radius around the main target
M.echo_targets = 3 -- maximum secondary targets hit by one shockwave

-- Frozen definitions. index 1..8 == quality 1..8.
local GLOW_PERHIT = { 0, 0, 0.10, 0.15, 0.20, 0.25, 0.35, 0.50 }
local GLOW_CAP = { 0, 0, 0.30, 0.45, 0.70, 1, 1.50, 2 }
local ECHO_RATIO = { 0, 0, 0.10, 0.15, 0.20, 0.30, 0.45, 0.60 }
local ECHO_CAP = { 0, 0, 8, 12, 18, 26, 38, 54 }

-- Read-only copies for QA / tooltip code; never mutate these tables.
M.glow_perhit = { 0, 0, 0.10, 0.15, 0.20, 0.25, 0.35, 0.50 }
M.glow_cap = { 0, 0, 0.30, 0.45, 0.70, 1, 1.50, 2 }
M.echo_ratio = { 0, 0, 0.10, 0.15, 0.20, 0.30, 0.45, 0.60 }
M.echo_cap = { 0, 0, 8, 12, 18, 26, 38, 54 }

-- Fail fast if the approved tables were ever edited into an invalid shape.
-- This does not compute or fit values; it only rejects corruption.
local function IntegrityCheck()
    assert(
        #GLOW_PERHIT == 8 and #GLOW_CAP == 8 and #ECHO_RATIO == 8 and #ECHO_CAP == 8,
        "crafted-exclusive-traits: parameter table length must be 8"
    )
    for q = 1, 8 do
        assert(
            type(GLOW_PERHIT[q]) == "number" and GLOW_PERHIT[q] >= 0 and GLOW_PERHIT[q] <= GLOW_CAP[q],
            "crafted-exclusive-traits: glow perhit invalid at q" .. q
        )
        assert(
            type(GLOW_CAP[q]) == "number" and GLOW_CAP[q] >= 0,
            "crafted-exclusive-traits: glow cap invalid at q" .. q
        )
        assert(
            type(ECHO_RATIO[q]) == "number" and ECHO_RATIO[q] >= 0 and ECHO_RATIO[q] <= 1,
            "crafted-exclusive-traits: echo ratio invalid at q" .. q
        )
        assert(
            type(ECHO_CAP[q]) == "number" and ECHO_CAP[q] >= 0,
            "crafted-exclusive-traits: echo cap invalid at q" .. q
        )
    end
end
IntegrityCheck()

function M.ValidQuality(q)
    return type(q) == "number" and q >= 1 and q <= 8 and q == math.floor(q)
end

--- Returns the stored cooldown credit earned by one eligible glow hit, and the
--- maximum total credit that a single native shield cycle may bank.
function M.Glow(q)
    assert(M.ValidQuality(q), "invalid quality")
    return GLOW_PERHIT[q], GLOW_CAP[q]
end

--- Returns the fraction of a successfully parried ordinary damage that becomes
--- pending shockwave energy, and the per-secondary-target damage cap.
function M.Echo(q)
    assert(M.ValidQuality(q), "invalid quality")
    return ECHO_RATIO[q], ECHO_CAP[q]
end

return M
