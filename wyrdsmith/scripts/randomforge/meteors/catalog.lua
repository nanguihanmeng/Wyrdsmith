local Language = require("randomforge/language")

local Catalog = {}

local ore_grades = {
    { "凡品", "Common" },
    { "珍品", "Rare" },
    { "神品", "Mythic" },
}

Catalog.Rock = "rf_celestial_meteor"
Catalog.Bank = "rf_meteor"
Catalog.Atlas = "images/inventoryimages/rf_meteor.xml"
Catalog.Families = {
    mosaic = {
        "马赛克裸地",
        { "斑岩矿", "三色晶", "天坠髓" },
        {
            "灰褐石面嵌着红蓝角砾。",
            "三色矿块在暗石里紧紧咬合。",
            "银白熔痕穿过红蓝晶块。",
        },
    },
    rocky = {
        "岩石地",
        { "灰铁矿", "铁脉晶", "裂山髓" },
        {
            "薄薄的灰铁石层叠在一起。",
            "铁灰断层里泛着冷光。",
            "银光沿着错开的岩层流动。",
        },
    },
    grass = {
        "草地",
        { "青斑矿", "草纹晶", "凝露石" },
        {
            "灰绿石面留着水滴状的青斑。",
            "草青色的矿纹绕着石心盘旋。",
            "透亮的绿晶像凝住了一滴露水。",
        },
    },
    savanna = {
        "草原",
        { "黄壳矿", "金丝晶", "伏穗石" },
        {
            "赭黄石壳下藏着细细的金纹。",
            "层层金丝顺着石身延伸。",
            "金色晶丝在深琥珀层里交错。",
        },
    },
    forest = {
        "常绿森林",
        { "苔皮矿", "松纹晶", "林眠石" },
        {
            "暗绿矿皮下伸出几条针状细纹。",
            "松绿色的分枝纹埋在暗晶里。",
            "层叠的青绿晶脉在石心交织。",
        },
    },
    birch = {
        "桦树林",
        { "白皮矿", "琥纹晶", "藏秋石" },
        {
            "灰白石壳上有短黑纹，底下嵌着琥珀。",
            "深铜褐的矿层包着橙棕晶斑。",
            "枫红晶层里透出杏橙与珠白的折光。",
        },
    },
    marsh = {
        "沼泽",
        { "淤铁矿", "紫脉晶", "沉雾髓" },
        {
            "暗灰石身里弯着一道紫灰矿斑。",
            "烟紫晶脉沿着石身弯折。",
            "银紫和冰蓝的折光交错于深色晶层。",
        },
    },
    dragonfly = {
        "龙蝇沙漠",
        { "焦砂矿", "熔纹晶", "余焰心" },
        {
            "焦黑岩面有细密气孔和暗红裂纹。",
            "暗红晶片沿曲折的矿缝排列。",
            "黑石内部藏着层层白热色的熔晶。",
        },
    },
    oasis = {
        "绿洲沙漠",
        { "白砂矿", "盐纹晶", "沙藏泉" },
        {
            "粉白盐壳半埋着几颗浅蓝方晶。",
            "青蓝方晶透出柔和的光泽。",
            "水蓝折光流经盐壳下的错位晶层。",
        },
    },
    lunar = {
        "月岛",
        { "冷白矿", "月脉晶", "坠月髓" },
        {
            "雾蓝断面嵌着一弯青白矿纹。",
            "深蓝晶面里弯着一道钴蓝月纹。",
            "珠白月牙将彩光折入深靛晶层。",
        },
    },
}

function Catalog.OrePrefab(family, quality)
    return "rf_meteor_" .. family .. "_" .. quality
end

function Catalog.OreTier(prefab)
    if type(prefab) ~= "string" then
        return nil
    end
    local family, tier = prefab:match("^rf_meteor_([a-z]+)_([123])$")
    return family ~= nil and Catalog.Families[family] ~= nil and tonumber(tier) or nil
end

function Catalog.OreGrade(tier)
    local grade = ore_grades[tier]
    return grade ~= nil and Language.Text(grade[1], grade[2]) or nil
end

return Catalog
