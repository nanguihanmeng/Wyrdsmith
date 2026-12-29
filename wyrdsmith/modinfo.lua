name = "Wyrdsmith 命运锻造师"
author = "南桂寒梦"
version = "1.5.0"
description = "版本："
    .. version
    .. "\n"
    .. "亮茄与虚空的头部防具、护甲和武器新增毕业被动。亮茄积攒追伤，虚空用生命换盾，虚空镰刀随低血和连击提高伤害。\n"
    .. "旺达可以使用虚空血盾。亮茄头盔按旺达实际受到的年龄伤害累计反击回复。\n"
    .. "虚空盾全挡时保留骨甲特效，取消本次攻击的屏幕红边。击穿时仍会闪红。\n"
    .. "薇洛的战斗打火机以月焰或暗影焰点燃怪物时，这次燃烧产生的掉落物受到保护。"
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
