name = "Wyrdsmith 命运锻造师"
author = "南桂寒梦"
version = "1.0.0"
description = "版本："
    .. version
    .. "\n原版里，同一张配方做出来的装备大多一样。玩到后期，想变强通常就得换一件装备。可有时候，你就是喜欢手里那把用顺了的武器，想让它再陪你打几场。"
    .. "\n《命运锻造师》给装备加了一条从做出来到慢慢养成的路线。制作武器和防具时，装备会随机获得品质和强度。同样做两把长矛，一把可能打得更疼，另一把可能更耐用。"
    .. "\n留意夜里坠落的陨石，里面或许会带来什么有用的东西..."
    .. "\n你还能查到一件装备是谁做的、用了它打赢过哪些首领。装备即使用坏了，也能重新修复打造，之前留下的记录会一起保留下来。"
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
