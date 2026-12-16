# 玩法入口与运行约定

游戏从 [`wyrdsmith/modmain.lua`](wyrdsmith/modmain.lua) 注册玩法。下一次发布的模组版本号修改 [`wyrdsmith/modinfo.lua`](wyrdsmith/modinfo.lua) 的 `version`。各玩法的规则版本标记用于识别旧存档，发布时沿用原有标记。

| 要改的内容 | 从哪里找 |
| --- | --- |
| 制作品质和强度 | `scripts/randomforge/crafting/crafting.lua` 接收原版制作结果，`equipment/quality_rules.lua` 定档，`components/rf_identity.lua` 应用并保存。 |
| 圣殿锻台 | `scripts/randomforge/crafting/terminal_forge.lua` 登记配方和检查站点，原配方的角色、技能和蓝图要求继续生效。终局配方范围按现有原版装备名单。 |
| 陨石坠落、矿物和动画 | `scripts/randomforge/meteors/registration.lua` 注册，`components/rf_meteor_scheduler.lua` 选址与预约，`prefabs/rf_meteor.lua` 处理开采阶段，贴图与动画从预制件的 `assets` 回溯。 |
| 精炼、开槽和复铸 | `scripts/randomforge/refinement/register_actions.lua` 注册动作，`meteor_refinement.lua` 和 `reforge.lua` 在服务端扣料，`slot_rules.lua` 管矿物及晶体规则。界面、库存图集和槽位显示从注册处追到 `screens`、`prefabs` 和 `presentation`。 |
| 首领猎迹和装备悬停 | `scripts/randomforge/history/boss_history.lua` 负责战斗结算，`history_data.lua` 管履历格式，界面从 `scripts/randomforge/presentation/native_hover.lua` 调用 `tooltip.lua`。 |
| 旺达警钟草稿 | `components/rf_borrowed_time.lua` 处理受击与暂缓老化，`scripts/randomforge/equipment/borrowed_time_rules.lua` 管数值及同步单位，`presentation/borrowed_time_hud.lua` 显示头顶小钟。图集由 `modmain.lua` 注册。 |
| 薇洛的打火机 | 从 `modmain.lua` 找注册。 `scripts/randomforge/equipment/willow_lighter.lua` 管近战、亲和与月光命中，`lighter_fuel.lua` 管燃料、熄火和补给，`lighter_burn.lua` 管灼烧与易伤，`lighter_bernie.lua` 管大伯尼减伤。 `lighter_state.lua` 提供装备状态查询和在途月光弹体的有效性判定，`lighter_rules.lua` 管数值。 `presentation/lighter_effects.lua` 和 `prefabs/rf_lighter_fx.lua` 管声画与月光投射物，`refinement/reforge_equipment.lua` 接入原物复铸。 |
| 月晷草稿 | `scripts/randomforge/meteors/survey_actions.lua` 管动作和 RPC，`survey.lua` 负责观测及扣料，`components/rf_meteor_survey_receipt.lua` 保存上次结果，`screens/rf_meteor_survey.lua` 和 `presentation/meteor_survey_map.lua` 显示坐标与图标。 |

表中 `scripts` 路径相对于 `wyrdsmith/`。外观图集位于 `wyrdsmith/images/`，动画位于 `wyrdsmith/anim/`。

## 维护时要保留的行为

- **终局扣料。** 原版 Builder 的构建流程先准备成品，终局模块拦截本次材料移除，把实物暂存到成品成功交付为止。失败时退回原实体，保留暗影香炉等材料的状态。原版允许满包时落地，核对退料应看物品去向。
- **首领战绩。** 同一遭遇按单把武器累计有效贡献，击败时才按该场门槛写入武器履历。兼容遭遇由各自的注册及结算入口提供归属。迁移和复铸要保留已取得的战绩。
- **装备存档。** `rf_identity` 校验记录及规则标记。变更时核对旧记录、玉佩还原和原生升级，对未知记录保留隔离逻辑。以 `quality_rules.lua` 的接受条件和 `reforge.lua` 的恢复入口为准。
- **显示快照。** `prefabs/rf_display_state.lua` 声明的网络字段，和 `presentation/display_state.lua` 的写入与读取、`tooltip.lua` 的格式化共同生效。普通伤害、普通防护、位面防护、位面伤害和未缩放防护是独立数值。外观 ID 由 `fx_profiles.lua` 显式定义，已有编号继续指向同一装备。

## 本地检查

仓库根目录运行 `lua5.1 tests/rules.lua` 和 `stylua --check --config-path stylua.toml wyrdsmith tests`。这两项无需安装游戏。涉及原生动作、存档恢复或分片通信时，继续按贡献指南在隔离世界确认对应场景。
