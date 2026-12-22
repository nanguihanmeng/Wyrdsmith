package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local Wreath = require("randomforge/equipment/wraith_wreath")
local Rules = require("randomforge/equipment/quality_rules")
local Durability = require("randomforge/equipment/durability")
local WreathRules = require("randomforge/equipment/wreath_rules")
local Recipe = require("randomforge/crafting/wreath_recipe")
local Terminal = require("randomforge/crafting/terminal_forge")

local now = 0
function GetTime()
    return now
end
function math.clamp(n, a, b)
    return math.max(a, math.min(b, n))
end
TUNING = {
    TOTAL_DAY_TIME = 480,
    FULL_ABSORPTION = 1,
    ARMOR_RUINSHAT_PROC_CHANCE = 0.33,
    ARMOR_RUINSHAT_DURATION = 4,
    ARMOR_RUINSHAT_COOLDOWN = 5,
    ARMOR_RUINSHAT_DMG_AS_SANITY = 0.05,
}
EQUIPSLOTS = { HEAD = "head" }
LuckFormulas = { RuinsHatProc = {} }
local roll = true
function ShouldProcOnAttackedOrBlocked(_, _, data)
    return data ~= nil and data.attacker ~= nil and not data.redirected
end
function TryLuckRoll(_, chance, formula)
    assert(chance == 0.33 and formula == LuckFormulas.RuinsHatProc)
    return roll
end

local function entity()
    local e = { components = {}, tags = {}, listeners = {}, tasks = {}, valid = true }
    function e:IsValid()
        return self.valid
    end
    function e:HasTag(tag)
        return self.tags[tag] == true
    end
    function e:AddTag(tag)
        self.tags[tag] = true
    end
    function e:RemoveTag(tag)
        self.tags[tag] = nil
    end
    function e:ListenForEvent(event, fn, source)
        source = source or self
        source.listeners[event] = source.listeners[event] or {}
        source.listeners[event][fn] = self
    end
    function e:RemoveEventCallback(event, fn, source)
        source = source or self
        if source.listeners[event] then
            source.listeners[event][fn] = nil
        end
    end
    function e:PushEvent(event, data)
        local callbacks = {}
        for fn, listener in pairs(self.listeners[event] or {}) do
            callbacks[#callbacks + 1] = { fn, listener }
        end
        for _, entry in ipairs(callbacks) do
            entry[1](self, data)
        end
    end
    function e:DoTaskInTime(delay, fn)
        local task = { at = now + delay, fn = fn, cancelled = false }
        function task:Cancel()
            self.cancelled = true
        end
        self.tasks[#self.tasks + 1] = task
        return task
    end
    function e:advance()
        for _, task in ipairs(self.tasks) do
            if not task.cancelled and task.at <= now then
                task.cancelled = true
                task.fn()
            end
        end
    end
    function e:RemoveComponent(name)
        self.components[name] = nil
    end
    return e
end

local spawned = {}
function SpawnPrefab(name)
    local fx = { name = name, valid = true, entity = {}, Transform = {}, AnimState = {}, Follower = {} }
    function fx:IsValid()
        return self.valid
    end
    function fx:Remove()
        self.valid = false
    end
    function fx:kill_fx()
        self.valid = false
    end
    function fx.entity:SetParent(parent)
        self.parent = parent
    end
    function fx.entity:GetParent()
        return self.parent
    end
    function fx.Transform:SetPosition() end
    function fx.AnimState:PlayAnimation(anim)
        self.anim = anim
    end
    function fx.AnimState:PushAnimation(anim)
        self.next = anim
    end
    function fx.Follower:FollowSymbol(_, symbol)
        assert(symbol == "swap_hat")
    end
    spawned[#spawned + 1] = fx
    return fx
end

local owner = entity()
owner.entity = {}
owner.GUID = 1
owner.prefab = "wendy"
owner:AddTag("player")
owner.components.sanity = {
    delta = 0,
    DoDelta = function(self, delta)
        self.delta = self.delta + delta
    end,
}
local item = entity()
item.prefab = WreathRules.prefab
item.components.inventoryitem = { owner = owner }
item.components.equippable = {
    dapperness = 1,
    IsEquipped = function()
        return true
    end,
}
local perish = { perishtime = 4800, percent = 1 }
function perish:GetPercent()
    return self.percent
end
function perish:SetNewMaxPerishTime(t)
    self.perishtime = t
end
function perish:SetPercent(p)
    self.percent = p
    item:PushEvent("perishchange", { percent = p })
end
function perish:Perish()
    error("unexpected break")
end
item.components.perishable = perish
function item:AddComponent(name)
    local c = {}
    if name == "armor" then
        c.conditionlossmultipliers = {
            Get = function()
                return 1
            end,
        }
        function c:InitCondition(amount, absorb)
            self.condition, self.maxcondition, self.absorb_percent = amount, amount, absorb
        end
        function c:SetAbsorption(value)
            self.absorb_percent = value
        end
        function c:GetAbsorption()
            return self.absorb_percent
        end
        function c:TakeDamage(amount)
            self:SetCondition(self.condition - amount)
            if self.ontakedamage then
                self.ontakedamage(item, amount)
            end
            item:PushEvent("armordamaged", amount)
        end
    elseif name == "waterproofer" then
        function c:SetEffectiveness(n)
            self.value = n
        end
    elseif name == "insulator" then
        function c:SetSummer() end
        function c:SetInsulation(n)
            self.value = n
        end
    end
    self.components[name] = c
    return c
end

local inventory = {}
function inventory:GetEquippedItem()
    return item
end
function inventory:ApplyDamage(amount)
    item.components.armor:TakeDamage(amount)
    return 0
end
owner.components.inventory = inventory
Wreath.InstallPlayer(owner)
assert(Wreath.InstallItem(item))
Wreath.Apply(item, 2, 0)
local armor = item.components.armor
assert(armor.maxcondition == 315 and perish.perishtime == 14400)
assert(Durability.SharedPerishable(item) == perish)
assert(spawned[1].name == "tophat_shadow_fx")
local monster = entity()
monster:AddTag("monster")
local player = entity()
player:AddTag("player")
owner:PushEvent("attacked", { attacker = monster, redirected = true })
assert(not item:HasTag("forcefield"))
roll = false
owner:PushEvent("attacked", { attacker = monster })
assert(not item:HasTag("forcefield"))
roll = true
owner:PushEvent("attacked", { attacker = monster })
assert(item:HasTag("forcefield") and armor:GetAbsorption() == 1)
inventory:ApplyDamage(100, monster)
assert(armor.condition == 310 and owner.components.sanity.delta == -5)
assert(spawned[2].AnimState.anim == "hit")
inventory:ApplyDamage(100, player)
assert(armor.condition == 290 and owner.components.sanity.delta == -10)
local set_percent = perish.SetPercent
function perish:SetPercent(percent)
    self.SetPercent = set_percent
    set_percent(self, percent)
    armor:TakeDamage(10)
end
inventory:ApplyDamage(100, monster)
assert(armor.condition == 275 and owner.components.sanity.delta == -15.5)
now = 4
item:advance()
assert(not item:HasTag("forcefield") and armor:GetAbsorption() == 0.6)
owner:PushEvent("attacked", { attacker = monster })
assert(not item:HasTag("forcefield"))
now = 9
owner:PushEvent("attacked", { attacker = monster })
assert(item:HasTag("forcefield"))
local identity = { inst = item, record = Rules.NewRecord(2, 0, item.prefab) }
assert(Durability.CanApply(identity))
Durability.Remove(identity)
Durability.ForgetComponent(identity, Wreath.Remove(item))
assert(item.components.armor == nil and perish.perishtime == 4800)
assert(Durability.SharedPerishable(item) == nil)
assert(not item:HasTag("forcefield") and not item:HasTag("hide_percentage"))
owner:PushEvent("attacked", { attacker = monster })
assert(not item:HasTag("forcefield"))
assert(Wreath.Remove(item) == nil)
local other_armor = {}
item.components.armor = other_armor
assert(not Wreath.InstallItem(item) and item.components.armor == other_armor)
assert(Durability.SharedPerishable(item) == nil and perish.perishtime == 4800)
item.components.armor = nil
assert(Wreath.InstallItem(item) and item.components.armor ~= armor)
assert(Durability.CanApply(identity))
assert(Durability.SharedPerishable(item) == perish)

local health_curve = { 0, 0, 0.05, 0.10, 0.20, 0.35, 0.60, 1.00 }
local lunar_damage = { 0, 0, 1, 2, 4, 7, 10, 18 }
local lunar_defense = { 0, 0, 1, 2, 5, 9, 13, 20 }
local vulnerability = { 0, 0, 0.005, 0.01, 0.02, 0.035, 0.075, 0.15 }
local team_planar = { 0, 0, 0.5, 1, 1.5, 2.5, 3.5, 5 }
for q = 1, 8 do
    assert(WreathRules.bonuses[q].health == health_curve[q])
    assert(WreathRules.bonuses[q].lunar_damage == lunar_damage[q])
    assert(WreathRules.bonuses[q].lunar_defense == lunar_defense[q])
    assert(WreathRules.bonuses[q].lunar_vulnerability == vulnerability[q])
    assert(WreathRules.bonuses[q].lunar_team_planar == team_planar[q])
end

local registered
Recipe.Register(
    function(name, ingredients, tech, options)
        registered = { name = name, ingredients = ingredients, tech = tech, options = options }
    end,
    function(name, count)
        return { name = name, count = count }
    end,
    "magic2",
    {
        NAMES = { GHOSTFLOWERHAT = "Wraith's Wreath" },
        RECIPE_DESC = {},
    }
)
assert(registered.name == WreathRules.recipe and registered.tech == "magic2")
assert(registered.options.product == WreathRules.prefab and registered.options.nounlock)
assert(registered.options.builder_skill == "wendy_ghostflower_hat")
assert(
    registered.ingredients[1].count == 4
        and registered.ingredients[2].count == 4
        and registered.ingredients[3].count == 10
)
assert(Rules.IsCraft(item, { name = WreathRules.recipe, product = WreathRules.prefab }))
assert(not Rules.IsCraft(item, { name = WreathRules.prefab, product = WreathRules.prefab }))
AllRecipes = {
    [WreathRules.recipe] = {
        name = WreathRules.recipe,
        product = WreathRules.prefab,
        builder_skill = registered.options.builder_skill,
    },
    [WreathRules.prefab] = { name = WreathRules.prefab, product = WreathRules.prefab },
    [Rules.CraftingRecipeName("lighter")] = { name = Rules.CraftingRecipeName("lighter"), product = "lighter" },
}
local terminal_recipe
Terminal.Register(function(name, ingredients, tech, options)
    assert(name == "rf_ultimate_ghostflowerhat" and tech == "vault")
    terminal_recipe = { name = name, product = options.product, skill = options.builder_skill }
    return terminal_recipe
end, function(name, count)
    return { name = name, count = count }
end, "vault", { NAMES = { GHOSTFLOWERHAT = "Wraith's Wreath" }, RECIPE_DESC = {} })
assert(Terminal.HasRecipe(WreathRules.prefab) and not Terminal.HasRecipe("lighter"))
assert(terminal_recipe.product == WreathRules.prefab and terminal_recipe.skill == "wendy_ghostflower_hat")
local skilled = false
local builder = {
    CanLearn = function(_, recipe)
        return recipe == terminal_recipe.name and skilled
    end,
}
assert(not Terminal.CanCraft(builder, terminal_recipe))
skilled = true
assert(Terminal.CanCraft(builder, terminal_recipe))
print("Wreath shield, lifecycle and recipes passed.")
