name = "Wyrdsmith 命运锻造师"
author = "南桂寒梦"
version = "1.5.2"
description = "版本："
    .. version
    .. "\n"
    .. "龙蝇矿余焰新增首刀溅射。脱战 4 秒或直接击杀主目标后刷新首刀，同一目标 4 秒内三次有效命中也可触发。\n"
    .. "修复镶龙蝇矿的近战武器击杀食人花眼球时的报错，以及薇洛月焰溅射时的目标失效报错。\n"
    .. "余焰改为飞散火星，精炼预览同步显示新规则。"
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
