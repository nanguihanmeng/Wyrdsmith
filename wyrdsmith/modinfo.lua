name = "Wyrdsmith 命运锻造师"
author = "南桂寒梦"
version = "1.4.0"
description = "版本："
    .. version
    .. "\n"
    .. "新玩家首次进入世界时会收到一本《现世神兵录》。\n手柄玩家可按住原版背包修饰键查看装备和矿石详情，并用肩键翻阅神兵录和精炼列表。\n键鼠悬停时，矿名按品质着色，神品矿名带有流彩。按住 Shift 可查看矿石品质、适配装备和精炼效果。\n火腿棒、晨星锤、旺达警钟与薇洛打火机在完成十次复铸后，可在脱战时恢复保鲜或燃料。\n旺达警钟现在可以识别原版爆弹和特定光束的直接伤害。\n温蒂可通过魔法二本制作护甲花冠，获得战斗护罩，并为阿比盖尔提供与暗影或月亮亲和相符的强化。\n花冠详情会随佩戴者与当前亲和更新。"
icon_atlas = "modicon.xml"
icon = "modicon.tex"
api_version = 10
dst_compatible = true
dont_starve_compatible = false
reign_of_giants_compatible = false
all_clients_require_mod = true
client_only_mod = false
server_only_mod = false
configuration_options = {
    {
        name = "language",
        label = "Language / 语言",
        hover = "Language for equipment quality, strength, and other core text. / 切换品质、强度等基础文案。",
        options = {
            { description = "简体中文", data = "zh" },
            { description = "English", data = "en" },
        },
        default = "zh",
    },
}
