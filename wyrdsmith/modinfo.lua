name = "Wyrdsmith 命运锻造师"
author = "南桂寒梦"
version = "1.4.1"
description = "版本："
    .. version
    .. "\n"
    .. "薇洛可在圣殿锻台铸造满油、逆天品质、强度 10 的战斗打火机。\n薇洛的战斗打火机配方加入武器、魔法和角色专属栏。首次在暗影操控器制作后解锁，之后可离站制作。\n温蒂的护甲花冠首次制作需要暗影操控器，并可在防具、魔法和角色专属栏找到。首次制作后解锁，之后可离站制作。"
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
