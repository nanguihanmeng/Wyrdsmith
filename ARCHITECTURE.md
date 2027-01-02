# 玩法入口与运行约定

游戏从 [`wyrdsmith/modmain.lua`](wyrdsmith/modmain.lua) 注册玩法。下一次发布的模组版本号修改 [`wyrdsmith/modinfo.lua`](wyrdsmith/modinfo.lua) 的 `version`。各玩法的规则版本标记用于识别旧存档，发布时沿用原有标记。

| 要改的内容 | 从哪里找 |
| --- | --- |
| 制作品质和强度 | `scripts/randomforge/crafting/crafting.lua` 接收原版制作结果，`equipment/quality_rules.lua` 定档，`components/rf_identity.lua` 应用并保存。 |
| 圣殿锻台 | `crafting/terminal_forge.lua` 管终局配方、站点检查和全价扣料。能力勋章启用后，`compat/medal_terminal_forge.lua` 在世界初始化时登记方尖锏、红晶甲、蓝晶甲和活性触手尖刺。此阶段原配方已加载，客户端和专服会在创建玩家配方同步字段前完成登记。材料图集缺失时使用原版空白图标，占位仍显示对应材料数量。原配方的角色、技能和蓝图要求继续生效。 |
| 陨石坠落、矿物和动画 | `scripts/randomforge/meteors/registration.lua` 注册，`components/rf_meteor_scheduler.lua` 选址与预约，`prefabs/rf_meteor.lua` 处理开采阶段，贴图与动画从预制件的 `assets` 回溯。 |
| 精炼、开槽和复铸 | `scripts/randomforge/refinement/register_actions.lua` 注册动作，`meteor_refinement.lua` 和 `reforge.lua` 在服务端扣料，`slot_rules.lua` 管矿物及晶体规则。界面、库存图集和槽位显示从注册处追到 `screens`、`prefabs` 和 `presentation`。 |
| 首领猎迹和装备悬停 | `scripts/randomforge/history/boss_history.lua` 负责战斗结算，`history_data.lua` 管履历格式，界面从 `scripts/randomforge/presentation/native_hover.lua` 调用 `tooltip.lua`。 |
| 旺达警钟草稿 | `components/rf_borrowed_time.lua` 处理受击与暂缓老化，`scripts/randomforge/equipment/borrowed_time_rules.lua` 管数值及同步单位，`presentation/borrowed_time_hud.lua` 显示头顶小钟。图集由 `modmain.lua` 注册。 |
| 薇洛的打火机 | `scripts/randomforge/crafting/lighter_recipe.lua` 登记暗影操控器配方。战斗、燃料、灼烧、伯尼和装备状态分别见 `scripts/randomforge/equipment/` 下的 `willow_lighter.lua`、`lighter_fuel.lua`、`lighter_burn.lua`、`lighter_bernie.lua`、`lighter_state.lua`，数值见同目录的 `lighter_rules.lua`。魔术帽暗影特效见 `scripts/randomforge/presentation/lighter_aura.lua`，攻击效果见 `scripts/randomforge/presentation/lighter_effects.lua` 与 `scripts/prefabs/rf_lighter_fx.lua`，原物复铸见 `scripts/randomforge/refinement/reforge_equipment.lua`。 |
| 亮茄与虚空装备 | `equipment/endgame_sets.lua` 注册玩家状态，`endgame_set_loadout.lua` 读取装备资格，`endgame_set_rules.lua` 管品质参数。各件独立被动、血盾和追伤的结算见下节。 |
| 温蒂的花冠 | `crafting/wreath_recipe.lua` 注册魔法二本配方，原版配方继续生成普通服装。只有带锻造身份的花冠由 `equipment/wraith_wreath.lua` 接入护甲、阿比盖尔加成与天气效果。数值见 `wreath_rules.lua`，护罩见 `wreath_shield.lua`，暗影外观见 `presentation/wreath_aura.lua`。暗影亲和使用普攻和减伤，月亮亲和使用位面伤害、防御与共享印记。印记逻辑见 `equipment/wreath_lunar_mark.lua`，由 `prefabs/rf_wreath_lunar_mark.lua` 承载原版减益组件。 |
| 月晷草稿 | `scripts/randomforge/meteors/survey_actions.lua` 管动作和 RPC，`survey.lua` 负责观测及扣料，`components/rf_meteor_survey_receipt.lua` 保存上次结果，`screens/rf_meteor_survey.lua` 和 `presentation/meteor_survey_map.lua` 显示坐标与图标。 |

表中 `scripts` 路径相对于 `wyrdsmith/`。外观图集位于 `wyrdsmith/images/`，动画位于 `wyrdsmith/anim/`。

## 维护时要保留的行为

- **终局扣料。** 原版 Builder 的构建流程先准备成品，终局模块拦截本次材料移除，把实物暂存到成品成功交付为止。失败时退回原实体，保留暗影香炉等材料的状态。原版允许满包时落地，核对退料应看物品去向。
- **首领战绩。** 同一遭遇按单把武器累计有效贡献，击败时才按该场门槛写入武器履历。兼容遭遇由各自的注册及结算入口提供归属。迁移和复铸要保留已取得的战绩。
- **装备存档。** `rf_identity` 校验记录及规则标记。变更时核对旧记录、玉佩还原和原生升级，对未知记录保留隔离逻辑。以 `quality_rules.lua` 的接受条件和 `reforge.lua` 的恢复入口为准。
- **显示快照。** `prefabs/rf_display_state.lua` 声明的网络字段，和 `presentation/display_state.lua` 的写入与读取、`tooltip.lua` 的格式化共同生效。普通伤害、普通防护、位面防护、位面伤害和未缩放防护是独立数值。外观 ID 由 `fx_profiles.lua` 显式定义，已有编号继续指向同一装备。
- **逆天品质外观。** 强度 0–10 均可显示。`weapon_constellation.lua` 负责手持和落地武器星群，`armor_constellation.lua` 负责星冕、护甲星座和落地防具。兼容装备按已有适配类型使用通用轨道。每个客户端由 `glint_render.lua` 管理距离预算及销毁，`star_sprite.lua` 创建本地自发光精灵。改美术后运行 `python tools/build_constellation_art.py` 重建 `anim/rf_constellation.zip`。
- **战斗打火机。** 两种配方共用原版 `lighter` 和原版皮肤池。暗影操控器配方在制作时写入身份，已有合法身份的打火机继续按战斗版加载。精炼记录由打火机的伤害入口结算位面加成。归零、落地和转手会使旧的弹体与燃料周期内的连击失效。空机存档在载入各组件之前识别身份，以保留本体。复燃重建点火组件并恢复原版技能表现。持用和落地时调用魔术帽原生 `tophat_shadow_fx`，命中特效使用 `anim/rf_lighter_visuals.zip` 和 `sound/wyrdsmith_lighter.fev/.fsb`。

## 亮茄与虚空装备

表内未标目录的 Lua 文件位于 `wyrdsmith/scripts/randomforge/equipment/`，`presentation/` 与 `scripts/components/` 按表中路径定位。

| 要改的内容 | 文件 |
| --- | --- |
| 虚空风帽回场加速 | `voidcloth_hat_trait.lua` |
| 虚空长袍的连续来袭判定 | `voidcloth_armor_trait.lua` |
| 虚空镰刀的低血增伤与连击层数 | `voidcloth_scythe_trait.lua` |
| 当前生命、抵押上限、盾量与返还 | `voidcloth_shield.lua`，由 `scripts/components/rf_vitality.lua` 协调生命上限 |
| 旺达的年龄伤害与恢复上限 | `wanda_endgame_age.lua` 在警钟前扣盾，`wanda_age_damage_queue.lua` 按实际扣除的整年追踪每次敌袭。亮茄头盔累计同一次命中各帧的失血，首次扣血才触发清层。剩余年龄伤害结算后才可用亮茄头盔反击回复。年龄百分比使用未抵押上限，年龄治疗按抵押后上限截断 |
| 亮茄头盔的受伤后还击回血 | `lunarplant_hat_trait.lua` |
| 亮茄甲和荆棘甲的重击减免 | `lunarplant_armor_trait.lua` |
| 亮茄剑的理智增伤 | `lunarplant_sword_trait.lua` |
| 亮茄计次、计时储备及兑现回理智 | `lunarplant_followup.lua` |
| 两种追伤比例的预估与选择 | `endgame_followup_damage.lua` |
| 服务端装备资格、穿脱和战斗入口 | `endgame_set_loadout.lua`、`endgame_sets.lua`、`endgame_set_incoming.lua`、`endgame_set_outgoing.lua` |
| 品质曲线和悬停文案 | `endgame_set_rules.lua`、`presentation/endgame_set_tooltip.lua` |

从 `modmain.lua` 的玩家注册进入。装备身份沿用现有 `coverage_specials` 标记，头甲联动按品质较低的那件结算。普通和粗糙档保留原生机制。强度仍由原有装备属性链处理。

敌袭先经原版装备吸收与位面防御，再进防具被动与血盾。全额吸收时调用骨甲原生特效。溢出伤害沿用原版扣血，真实生命减少时清空镰刀层数。血盾以未抵押的有效生命上限为基线。消耗护盾返还对应上限，当前生命沿用实际值。换装失去资格、暂态过期和重新载入都会解除抵押。

虚空风帽的待触发加速、亮茄头盔待回的损血与虚空长袍已蓄的减伤随装备失效。穿回同一件或换成同档的另一件，玩家侧冷却仍在，新的受击重新积累状态。营火按环境伤害处理。有效敌袭中，血盾抵押返还由本次原生生命事件同步。全挡仍保留原来的受击红边和骨甲特效。

`endgame_set_outgoing.lua` 通过 `Combat:DoAttack` 和已结算的主命中识别叠层、买盾和追伤。追伤比算后沿原版受击入口结算一次，使用武器履历来源，并在实际扣除目标生命后消费储备。追伤储备与镰刀层数都属于战斗暂态。

用 `lua5.1 tests/endgame_sets.lua` 检查混档、身份隔离、血盾账目、镰刀上限和齐装文案。用 `lua5.1 tests/endgame_combat.lua` 检查通用受击链，用 `lua5.1 tests/wanda_endgame_age.lua` 检查旺达按帧扣血、归因和恢复。原生战斗回归在隔离世界用原版、上一个版本和候选版比较固定的命中节奏及伤害包。完整验收还需要观察真实首领攻防、骨甲特效和客户端悬停。

## 现世神兵录

- 配方、翻阅和图鉴范围见 [ledger_book.lua](wyrdsmith/scripts/randomforge/history/ledger_book.lua)。布局与按钮见 [书页界面](wyrdsmith/scripts/screens/rf_forge_ledger.lua)。
- 排序与时间边界见 [ledger_tables.lua](wyrdsmith/scripts/randomforge/history/ledger_tables.lua)，保留每个品质强度组合前十的原因见 [ledger_pool.lua](wyrdsmith/scripts/randomforge/history/ledger_pool.lua)。更新倍率规则后，地表重启时用当前规则重算已公示榜。新成绩仍在七日更新时公开。
- [世界组件](wyrdsmith/scripts/components/rf_forge_ledger.lua)保存历史池、候选与公示快照。[分片同步](wyrdsmith/scripts/randomforge/history/ledger_transport.lua)分开发送已公示榜与待更新候选。作者账号留在服务端，客户端只接收本人高亮标志。
- 洞穴首次同步历史榜时记录当前期次。曾同步过榜单的洞穴若错过公示，会在之后收到完整快照时补发当期消息，同一期次只发一次。已有合格锻造履历和日期的装备缺少显示名时，榜单显示「锻造者不详」。

从仓库根目录运行 `lua5.1 tests/ledger.lua`、`lua5.1 tests/ledger_screen.lua`、`lua5.1 tests/ledger_transport.lua` 和 `lua5.1 tests/ledger_hover.lua`，分别验证榜单规则、图鉴界面、分片同步和悬停名次。CI 也会执行这些测试。

前台实测使用隔离世界，操作见下方步骤及[贡献指南](CONTRIBUTING.md#怎么验证和写-pr)。

### 隔离世界回归

1. 在新世界制作一本神兵录和两件同种装备。将书放入原版书柜再取回，从物品栏右键翻阅。检查书签、翻页及返回位置。
2. 用两个账号制作同类装备，各自只应看到自己的作者名被高亮。即使名字相同，也按实际锻造账号区分。没有账号记录的旧装备维持普通颜色。
3. 用更新前的旧装备分别试缺料和成功复铸，再次复铸沿用原榜单身份。新终局锻造成品排除入榜并省略个人锻造字段。
4. 地表和洞穴各留一名玩家，一起等到下一次七日公示。两端应看到相同的更新日和名次，聊天栏各收到一条无落款公示。用各自持有的装备对照悬停名次。洞穴日切后才送达的候选如果被地表接纳，应等待下一期。隔离档重启后核对名次和闪标。
5. 在隔离候选改变倍率曲线并重启，确认已公示装备按新倍率重排，原品质、强度和履历可继续读回。NEW 只标有变化的榜，成功打开后消除。

## 本地检查

仓库根目录运行 `lua5.1 tests/rules.lua` 和 `stylua --check --config-path stylua.toml wyrdsmith tests`。这两项无需安装游戏。涉及原生动作、存档恢复或分片通信时，继续按贡献指南在隔离世界确认对应场景。

### 温蒂护甲花冠回归

四条入口均使用 `ghostflowerhat`。锻造身份决定是否加载护甲与专属效果。

| 入口 | 预期 |
| --- | --- |
| 原版幽魂花冠配方 | 产出普通服装，保留原版保鲜和穿戴行为。 |
| 魔法二本 `rf_armored_ghostflowerhat` | 温蒂需激活幽魂花冠技能。消耗 4 铥矿、4 噩梦燃料、10 哀悼荣耀，随机生成品质和强度。 |
| 圣殿锻台 `rf_ultimate_ghostflowerhat` | 继承幽魂花冠技能要求，按圣殿锻台事务扣料，产出逆天·强度 10 的花冠。 |
| 既有花冠读档 | 合法锻造记录接入新版规则，沿用品质、强度、履历和剩余保鲜比例。无身份的花冠继续保持原版行为。 |

常规与终局制作共用配方名解析，终局制作沿用圣殿锻台的资格和扣料流程。[配方名解析](wyrdsmith/scripts/randomforge/equipment/quality_rules.lua) · [圣殿锻台](wyrdsmith/scripts/randomforge/crafting/terminal_forge.lua)

装备身份先安装花冠适配，再应用通用护甲与耐久规则。花冠的 `Perishable` 提供共享百分比，护甲提供上限和挡伤。清理先恢复通用基线，再拆下适配创建的护甲并释放该组件的耐久缓存。[装备身份](wyrdsmith/scripts/components/rf_identity.lua) · [耐久组件适配](wyrdsmith/scripts/randomforge/equipment/durability.lua)

花冠只在 `Inventory:ApplyDamage` 到 `Armor:TakeDamage` 的对应调用上使用战斗减耗。同步回调内的额外非战斗磨损独立结算。护罩管理触发、理智计费和卸下清理。原版道具和其他模组预先安装的护甲组件由其自身负责。[花冠挡伤](wyrdsmith/scripts/randomforge/equipment/wraith_wreath.lua) · [护罩](wyrdsmith/scripts/randomforge/equipment/wreath_shield.lua)

读档时，如果花冠已挂载外部护甲，锻造身份会暂时隔离，锻造效果暂停。原身份记录随存档保留。在可接入的环境重新加载后，合法记录会恢复锻造效果。卸下本模组创建的护甲后重新接入时，吸收倍率随新的护甲组件重新安装。[身份接入](wyrdsmith/scripts/components/rf_identity.lua) · [吸收倍率](wyrdsmith/scripts/randomforge/equipment/armor_effect.lua)

护罩激活时，怪物命中按基础磨损的 5% 结算，优先于五秒内后续命中的 20% 减耗；护罩外仍适用五秒内的 20%。每次命中最高消耗最大耐久的 25%，理智按原版未缩减磨损计费。基础保鲜为 30 天，并随共享耐久上限同比例增长。

月亮印记持续 2 秒，随战斗结束自然消退，不写入目标存档。同档印记刷新，较强印记替换，较弱印记不延长原印记。易伤乘在所有来源的普通伤害上。额外位伤走原版独立的位面通道，对存活玩家和满足玩家归属判定的随从生效。

在仓库根目录运行以下三个 Lua 5.1 测试。CI 也执行它们。

```sh
lua5.1 tests/wreath_combat_wear.lua
lua5.1 tests/wreath_shield.lua
lua5.1 tests/wreath_lunar_mark.lua
```

用 DST Build 768736 和一个隔离世界复验旧档。先用已发布的 1.3.2 从温蒂原版配方制出一件带身份和履历的旧花冠，留下一部分磨损，并准备一件无身份花冠作为对照。记下两件的保鲜比例以及锻造件的品质、强度、履历和耐久上限。将两件放入同一个箱子，保存退出。用同一个本地模组目录名替换为候选后读回该世界。锻造件应保留记录和比例，按新版基础耐久 315 与现有品质、强度、复铸规则计算上限。普通花冠应保留原版保鲜并且没有护甲组件。再次保存并重开，核对上述结果。

单独复验终局资格与扣料。用温蒂在圣殿锻台分别检查未激活技能和已激活但缺料的状态。满足技能和材料要求后制作一次，核对产物为逆天·强度 10，且只扣除一份完整的终局材料。

### 薇洛战斗打火机回归

在本地测试世界用薇洛开始，启用同一份候选模组。涉及命中和矿石时使用有足够血量的敌怪。以下步骤适用于 DST Build 765779。

1. **制作与身份。** 用原版配方做一把，再到暗影操控器用 1 颗红宝石、1 颗铥矿、1 个活木和 3 个噩梦燃料制作战斗版。两把同名，后者才有锻造身份和暗影粒子。离开制作站后，战斗配方无法再次制作。
2. **月岛矿与读档。** 用一把有油、未精炼的战斗版，在暗影操控器的陨石精炼面板镶入神品月岛矿。普通品质、强度 0 时，薇洛无亲和的位面增量应为 15，点出月亮亲和时位面总值应为 21。保存退出后重进，在同一形态下检查面板和命中数值。换给其他角色或用到空机，月岛矿加成停止生效。
3. **精炼失败退料。** 在隔离的本地房主世界手持一把有油、未镶嵌的战斗版，先打开精炼界面并备好月岛矿。把下面一行粘贴到游戏的**服务端控制台**，再点一次精炼锤。确认操作失败、原矿退回、槽位与位面伤害维持原值。随即再点一次，应正常精炼并扣除一份矿石。这个用例让扣料后的第一次身份发布失败，交易回滚后便可走正常发布。

   ```lua
   local id = ThePlayer.components.inventory:GetEquippedItem(EQUIPSLOTS.HANDS).components.rf_identity; local publish = id.Publish; id.Publish = function(self) self.Publish = publish; error("lighter refinement rollback test") end
   ```

4. **龙蝇矿首刀、连击与补油。** 用有油的近战战斗打火机镶入龙蝇矿，附近留一个合格的副目标。连续 4 秒没有被敌怪锁定或打出有效命中后，验证第一刀溅射，继续打同一目标时再打满三次才溅射。换到另一只活目标时，验证新目标的前三刀依次为计数、计数、溅射。直接击杀当前主目标后，验证下一刀可立即溅射。补油检查应在首刀资格已消耗、仍被锁定且主目标存活时进行。打出两次有效命中后将燃料耗尽并补满，在旧连击剩余时间内重新起手，确认补油后的前三刀从头计数。前台分别查看中英文精炼预览，确认触发条件及近战形态提示都在面板边框内。
5. **弹体、声音与画面。** 月亮亲和分别试命中、落空及飞行中转手。只在有效命中时扣 48 点油，归属失效的弹体取消。默认皮肤下前台查看战斗版手持、落地和入包三个状态，暗影粒子应跟随物品，入包后清除。油尽后仍可用 17 点基础伤害近战，最后一次有油攻击先完成结算，再熄火并提示。
