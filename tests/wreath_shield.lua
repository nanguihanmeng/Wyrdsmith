package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local Wreath = require("randomforge/equipment/wraith_wreath")
local Rules = require("randomforge/equipment/quality_rules")
local ArmorEffect = require("randomforge/equipment/armor_effect")
local ArmorRules = require("randomforge/equipment/armor_rules")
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
inventory:ApplyDamage(100, monster)
assert(armor.condition == 270 and owner.components.sanity.delta == -20.5)
inventory:ApplyDamage(100, monster)
assert(armor.condition == 265 and owner.components.sanity.delta == -25.5)
now = 13
item:advance()
assert(not item:HasTag("forcefield") and armor:GetAbsorption() == 0.6)
inventory:ApplyDamage(100, monster)
assert(armor.condition == 245 and owner.components.sanity.delta == -25.5)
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

local add_component = item.AddComponent
item = entity()
item.prefab = WreathRules.prefab
item.components.inventoryitem = { owner = owner }
item.components.equippable = {
    dapperness = 1,
    IsEquipped = function()
        return true
    end,
}
perish = { perishtime = 4800, percent = 0.42 }
function perish:GetPercent()
    return self.percent
end
function perish:SetNewMaxPerishTime(value)
    self.perishtime = value
end
function perish:SetPercent(value)
    self.percent = value
    item:PushEvent("perishchange", { percent = value })
end
function perish:Perish()
    error("unexpected partial-condition break")
end
item.components.perishable = perish
item.AddComponent = add_component
assert(Wreath.InstallItem(item))
local partial_armor = item.components.armor
assert(partial_armor.maxcondition == 315)
assert(math.abs(partial_armor.condition - 132.3) < 1e-8)
local partial_identity = { inst = item, record = Rules.NewRecord(2, 0, item.prefab) }
assert(Durability.Apply(partial_identity))
assert(partial_armor.maxcondition == 315 and math.abs(partial_armor.condition - 132.3) < 1e-8)
partial_armor:TakeDamage(10)
assert(math.abs(partial_armor.condition - 122.3) < 1e-8)
assert(math.abs(perish.percent - 122.3 / 315) < 1e-8)
assert(Wreath.Remove(item) == partial_armor)
assert(item.components.armor == nil and perish.perishtime == 4800)
assert(Wreath.InstallItem(item))
local reinstalled_armor = item.components.armor
assert(math.abs(reinstalled_armor.condition - 122.3) < 1e-8)
reinstalled_armor:TakeDamage(10)
assert(math.abs(reinstalled_armor.condition - 112.3) < 1e-8)

local shared_identity = { inst = item, record = Rules.NewRecord(2, 1, item.prefab) }
assert(Durability.Apply(shared_identity))
assert(Wreath.Apply(item, 2, 0))
assert(reinstalled_armor:GetAbsorption() ~= nil)
local condition = reinstalled_armor.condition
local replacement_perish = { perishtime = 777, percent = 0.73 }
item.components.perishable = replacement_perish
local old_get, old_set, old_resize = perish.GetPercent, perish.SetPercent, perish.SetNewMaxPerishTime
local function detached_access()
    error("replaced perish component was accessed")
end
perish.GetPercent, perish.SetPercent, perish.SetNewMaxPerishTime = detached_access, detached_access, detached_access
assert(Durability.SharedPerishable(item) == nil)
assert(not Wreath.InstallItem(item) and not Wreath.Apply(item, 2, 0))
assert(not Durability.Apply(shared_identity))
assert(reinstalled_armor:GetAbsorption() == nil)
item:PushEvent("perishchange", { percent = replacement_perish.percent })
reinstalled_armor:TakeDamage(10)
Durability.Remove(shared_identity)
assert(reinstalled_armor.condition == condition and replacement_perish.percent == 0.73)
perish.GetPercent, perish.SetPercent, perish.SetNewMaxPerishTime = old_get, old_set, old_resize

local external_armor = {}
local external_equippable = { dapperness = 7 }
local external_perish = {
    perishtime = 777,
    SetNewMaxPerishTime = function(self, value)
        self.perishtime = value
    end,
}
local external_inventoryitem = { owner = owner }
item.components.armor = external_armor
item.components.equippable = external_equippable
item.components.perishable = external_perish
item.components.inventoryitem = external_inventoryitem
Durability.SetSharedPerishArmor(item, external_armor)
assert(Wreath.Remove(item) == reinstalled_armor)
assert(item.components.armor == external_armor and item.components.equippable == external_equippable)
assert(item.components.perishable == external_perish and external_perish.perishtime == 777)
assert(item.components.inventoryitem == external_inventoryitem and external_equippable.dapperness == 7)
assert(Durability.SharedPerishable(item) == external_perish)
assert(Wreath.Remove(item) == nil)

local first_armor = {
    GetAbsorption = function()
        return 0.6
    end,
}
local absorb_identity = { inst = { components = { armor = first_armor } } }
assert(ArmorEffect.Apply(absorb_identity, 2))
assert(first_armor:GetAbsorption() == ArmorRules.Resolve(0.6, 2))
local first_wrapper = first_armor.GetAbsorption
local function outer_wrapper(self)
    return first_wrapper(self)
end
first_armor.GetAbsorption = outer_wrapper
local function native_absorption()
    return 0.25, "native result"
end
local next_armor = { GetAbsorption = native_absorption }
absorb_identity.inst.components.armor = next_armor
assert(ArmorEffect.BaseAbsorption(absorb_identity) == 0.25)
assert(ArmorEffect.Apply(absorb_identity, 2))
local converted, native_result = next_armor:GetAbsorption()
assert(converted == ArmorRules.Resolve(0.25, 2) and native_result == "native result")
assert(first_armor.GetAbsorption == outer_wrapper and first_armor:GetAbsorption() == 0.6)
assert(ArmorEffect.BaseAbsorption(absorb_identity) == 0.25)
ArmorEffect.Remove(absorb_identity)
ArmorEffect.Remove(absorb_identity)
assert(next_armor.GetAbsorption == native_absorption)

local missing_item = entity()
missing_item.prefab = WreathRules.prefab
missing_item.components.equippable = { dapperness = 1 }
local missing_perish = {
    perishtime = 4800,
    GetPercent = function()
        return 1
    end,
    SetNewMaxPerishTime = function() end,
}
missing_item.components.perishable = missing_perish
missing_item.AddComponent = add_component
assert(Wreath.InstallItem(missing_item))
local missing_armor = missing_item.components.armor
missing_item.components.armor = nil
missing_item.components.equippable = nil
missing_item.components.perishable = nil
missing_item.components.inventoryitem = nil
assert(Wreath.Remove(missing_item) == missing_armor)
assert(Wreath.Remove(missing_item) == nil)

local invalid_item = entity()
invalid_item.prefab = WreathRules.prefab
invalid_item.components.equippable = { dapperness = 1 }
invalid_item.components.perishable = missing_perish
invalid_item.AddComponent = add_component
assert(Wreath.InstallItem(invalid_item))
invalid_item.valid = false
assert(Wreath.Remove(invalid_item) == nil)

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
local magic_three = { MAGIC = 3 }
Recipe.Register(
    function(name, ingredients, tech, options, filters)
        registered = { name = name, ingredients = ingredients, tech = tech, options = options, filters = filters }
    end,
    function(name, count)
        return { name = name, count = count }
    end,
    magic_three,
    {
        NAMES = { GHOSTFLOWERHAT = "Wraith's Wreath" },
        RECIPE_DESC = {},
    }
)
assert(registered.name == WreathRules.recipe and registered.tech == magic_three and magic_three.MAGIC == 3)
assert(registered.options.product == WreathRules.prefab and not registered.options.nounlock)
assert(registered.options.builder_skill == "wendy_ghostflower_hat")
assert(table.concat(registered.filters, ",") == "ARMOUR,MAGIC,CHARACTER")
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
    [Rules.CraftingRecipeName("lighter")] = {
        name = Rules.CraftingRecipeName("lighter"),
        product = "lighter",
        builder_tag = "pyromaniac",
    },
}
local terminal_recipes = {}
Terminal.Register(function(name, ingredients, tech, options)
    assert(name == "rf_ultimate_" .. options.product and tech == "vault")
    assert(options.station_tag == Terminal.station_tag and options.nounlock)
    assert(#ingredients == 6 and ingredients[6].name == "nightmarefuel" and ingredients[6].count == 666)
    options.name = name
    terminal_recipes[name] = options
    return options
end, function(name, count)
    return { name = name, count = count }
end, "vault", { NAMES = { GHOSTFLOWERHAT = "Wraith's Wreath" }, RECIPE_DESC = {} })
assert(Terminal.HasRecipe(WreathRules.prefab) and Terminal.HasRecipe("lighter"))
local terminal_recipe = assert(terminal_recipes.rf_ultimate_ghostflowerhat)
assert(terminal_recipe.product == WreathRules.prefab and terminal_recipe.builder_skill == "wendy_ghostflower_hat")
local skilled = false
local builder = {
    CanLearn = function(_, recipe)
        return recipe == terminal_recipe.name and skilled
    end,
}
assert(not Terminal.CanCraft(builder, terminal_recipe))
skilled = true
assert(Terminal.CanCraft(builder, terminal_recipe))
local terminal_lighter = assert(terminal_recipes.rf_ultimate_lighter)
assert(terminal_lighter.product == "lighter" and terminal_lighter.builder_tag == "pyromaniac")
local lighter_builder = {
    inst = { prefab = "wilson" },
    CanLearn = function()
        return true
    end,
}
assert(not Terminal.CanCraft(lighter_builder, terminal_lighter))
lighter_builder.inst.prefab = "willow"
assert(Terminal.CanCraft(lighter_builder, terminal_lighter))
print("Wreath shield, lifecycle and recipes passed.")
