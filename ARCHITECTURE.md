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
| 薇洛的打火机 | `scripts/randomforge/crafting/lighter_recipe.lua` 登记暗影操控器配方。战斗、燃料、灼烧、伯尼和装备状态分别见 `scripts/randomforge/equipment/` 下的 `willow_lighter.lua`、`lighter_fuel.lua`、`lighter_burn.lua`、`lighter_bernie.lua`、`lighter_state.lua`，数值见同目录的 `lighter_rules.lua`。魔术帽暗影特效见 `scripts/randomforge/presentation/lighter_aura.lua`，攻击效果见 `scripts/randomforge/presentation/lighter_effects.lua` 与 `scripts/prefabs/rf_lighter_fx.lua`，原物复铸见 `scripts/randomforge/refinement/reforge_equipment.lua`。 |
| 月晷草稿 | `scripts/randomforge/meteors/survey_actions.lua` 管动作和 RPC，`survey.lua` 负责观测及扣料，`components/rf_meteor_survey_receipt.lua` 保存上次结果，`screens/rf_meteor_survey.lua` 和 `presentation/meteor_survey_map.lua` 显示坐标与图标。 |

表中 `scripts` 路径相对于 `wyrdsmith/`。外观图集位于 `wyrdsmith/images/`，动画位于 `wyrdsmith/anim/`。

## 维护时要保留的行为

- **终局扣料。** 原版 Builder 的构建流程先准备成品，终局模块拦截本次材料移除，把实物暂存到成品成功交付为止。失败时退回原实体，保留暗影香炉等材料的状态。原版允许满包时落地，核对退料应看物品去向。
- **首领战绩。** 同一遭遇按单把武器累计有效贡献，击败时才按该场门槛写入武器履历。兼容遭遇由各自的注册及结算入口提供归属。迁移和复铸要保留已取得的战绩。
- **装备存档。** `rf_identity` 校验记录及规则标记。变更时核对旧记录、玉佩还原和原生升级，对未知记录保留隔离逻辑。以 `quality_rules.lua` 的接受条件和 `reforge.lua` 的恢复入口为准。
- **显示快照。** `prefabs/rf_display_state.lua` 声明的网络字段，和 `presentation/display_state.lua` 的写入与读取、`tooltip.lua` 的格式化共同生效。普通伤害、普通防护、位面防护、位面伤害和未缩放防护是独立数值。外观 ID 由 `fx_profiles.lua` 显式定义，已有编号继续指向同一装备。
- **战斗打火机。** 两种配方共用原版 `lighter` 和原版皮肤池。暗影操控器配方在制作时写入身份，已有合法身份的打火机继续按战斗版加载。精炼记录由打火机的伤害入口结算位面加成。归零、落地和转手会使旧的弹体与燃料周期内的连击失效。空机存档在载入各组件之前识别身份，以保留本体。复燃重建点火组件并恢复原版技能表现。持用和落地时调用魔术帽原生 `tophat_shadow_fx`，命中特效使用 `anim/rf_lighter_visuals.zip` 和 `sound/wyrdsmith_lighter.fev/.fsb`。

## 本地检查

仓库根目录运行 `lua5.1 tests/rules.lua` 和 `stylua --check --config-path stylua.toml wyrdsmith tests`。这两项无需安装游戏。涉及原生动作、存档恢复或分片通信时，继续按贡献指南在隔离世界确认对应场景。

### 薇洛战斗打火机回归

在本地测试世界用薇洛开始，启用同一份候选模组。涉及命中和矿石时使用有足够血量的敌怪。以下步骤适用于 DST Build 765779。

1. **制作与身份。** 用原版配方做一把，再到暗影操控器用 1 颗红宝石、1 颗铥矿、1 个活木和 3 个噩梦燃料制作战斗版。两把同名，后者才有锻造身份和暗影粒子。离开制作站后，战斗配方无法再次制作。
2. **月岛矿与读档。** 用一把有油、未精炼的战斗版，在暗影操控器的陨石精炼面板镶入神品月岛矿。普通品质、强度 0 时，薇洛无亲和的位面增量应为 15，点出月亮亲和时位面总值应为 21。保存退出后重进，在同一形态下检查面板和命中数值。换给其他角色或用到空机，月岛矿加成停止生效。
3. **精炼失败退料。** 在隔离的本地房主世界手持一把有油、未镶嵌的战斗版，先打开精炼界面并备好月岛矿。把下面一行粘贴到游戏的**服务端控制台**，再点一次精炼锤。确认操作失败、原矿退回、槽位与位面伤害维持原值。随即再点一次，应正常精炼并扣除一份矿石。这个用例让扣料后的第一次身份发布失败，交易回滚后便可走正常发布。

   ```lua
   local id = ThePlayer.components.inventory:GetEquippedItem(EQUIPSLOTS.HANDS).components.rf_identity; local publish = id.Publish; id.Publish = function(self) self.Publish = publish; error("lighter refinement rollback test") end
   ```

4. **龙蝇矿与补油。** 另取一把战斗版镶入龙蝇矿，保持近战形态。将燃料降到两次命中后接近归零的水平，旁边留一个可被溅射的敌怪。房主可用 `ThePlayer.components.inventory:GetEquippedItem(EQUIPSLOTS.HANDS).components.fueled:SetPercent(60 / 600)` 准备尾油，并提前备好以太余烬。连击两次后若仍有余油，用同一组件的 `MakeEmpty()` 归零。回油和再次命中要赶在旧连击的 4 秒窗口内。补油后前两次命中无溅射，新一轮第三次命中才触发。
5. **弹体、声音与画面。** 月亮亲和分别试命中、落空及飞行中转手。只在有效命中时扣 48 点油，归属失效的弹体取消。默认皮肤下前台查看战斗版手持、落地和入包三个状态，暗影粒子应跟随物品，入包后清除。油尽后仍可用 17 点基础伤害近战，最后一次有油攻击先完成结算，再熄火并提示。
