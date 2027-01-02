name = "Wyrdsmith 命运锻造师"
author = "南桂寒梦"
version = "1.5.4"
description = "版本："
    .. version
    .. "\n"
    .. "修复进服后饥饿、理智与生命上限显示异常，以及制作栏提示音反复播放的问题。\n"
    .. "启用能力勋章时，可在圣殿锻台定向铸造逆天品质、强度 10 的方尖锏、红晶甲、蓝晶甲和活性触手尖刺。\n"
    .. "红晶甲和蓝晶甲须先学会对应蓝图，两把武器沿用原有的勋章制作资格。"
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
