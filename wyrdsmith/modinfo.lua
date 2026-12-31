name = "Wyrdsmith 命运锻造师"
author = "南桂寒梦"
version = "1.5.1"
description = "版本："
    .. version
    .. "\n"
    .. "逆天品质装备在强度 0–10 都会显示星辰特效。\n"
    .. "武器环绕红金星群，落地后也能看见。头部防具有彩星星冕，护甲有两条交叉星环。"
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
