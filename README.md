# 影境演武 · Yingjing Yanwu

《影之刃零》的非官方演武 MOD。从游戏主菜单进入测试场、练习、挑战和 101 层浊梦。提供对决、连战、群战，以及轮回、难度、技能和配装设置。

An unofficial Phantom Blade Zero arena mod with testing, practice, boss challenges, and the 101-floor Dream Palace. The repository contains the mod source and interoperability configuration.

## 2.1.4 更新

- 修复标题页「MOD 与功能」在切换分类或退出时可能闪退的问题。
- 舞狮馆深处的舞狮尊主二阶段直接复用原版桩区，修复因桩区重叠导致的刷怪阻塞。
- 放宽首领回位判定。轻微越界和自行折返可继续战斗，明确跌落或持续卡死时再介入。
- 浊梦第 60 层玉璧使用原版转阶段定位点，并增加专用回位逻辑。
- 修复练习模式零轮回角色打开「能力调整」时缺少榕树之心支线的问题。

[完整更新说明](docs/RELEASE_NOTES_2.1.4.md)

[UE4SS 4.0.0 兼容内测 R1](tools/ue4ss_400_frame_compat/README.md) 针对 Steam CL-304629 的蓝图参数读取闪退，可单独构建和回滚。游戏内复测待完成。

## 2.1.3 更新

- 修复 2.1.2 中练习、挑战和浊梦因生成后的剧情组件处理报错而无法刷怪的问题。
- 修复泥头车在演武中缺少载具许可而无法召唤的问题。

[完整更新说明](docs/RELEASE_NOTES_2.1.3.md)

## 2.1.2 更新

- 修复演武误清理玩家召出的单位。四件召唤类影之武装的进化版接入原有的召唤放行与轮回等级计算。
- 修复玉璧转阶段、雷当二阶段锁定、首领越界回位和毕远战场的剧情铃铛。场地已就绪时，原版铃铛的重绑单独重试。
- 浊梦开场有敌人离场时，会尝试换落点重开当前层。多次恢复失败时可通过系统菜单退出。

[完整更新说明](docs/RELEASE_NOTES_2.1.2.md)

## 2.1.1 更新

- 适配 Steam 1.0304629 的存档队列、存档资格诊断和浊梦 AI 压力。Epic 保留原有参考版，更新后的构建由安装器核对存档接口和地图索引。
- 修复场地保护、群战仇恨与死亡重试后空气墙残留。舞狮尊主恢复原版生成流程，二阶段保留梅花桩。

[完整更新说明](docs/RELEASE_NOTES_2.1.1.md)

## 2.1.0 更新

- **52 处原版存点场地。** 场地按模式和目标开放。独立场地具备专用铃铛、雾门和首领回位规则。多场地连战按阶段切换，保留本轮战斗状态。
- **新版演武菜单。** 测试场、练习和挑战统一使用分级菜单，场地随模式和目标筛选。战斗音乐支持试听、暂停和继续。演武铃显示对应场地名，练习和挑战可从铃铛打开新版菜单更换目标。
- **角色档位与装备调整。** 原版存点流程可按「牢」及轮回档位配置角色属性、收集品和装备。场地铃铛支持免费强化武器和切换铸魂。
- **测试场木桩。** 支持显示最近伤害、累计伤害、命中次数和 DPS。按 **F8** 生成、**Delete** 清零、**F10** 清除当前木桩。
- **连战与首领机制。** 新增「七星鸳鸯阵」与「少主护卫：铁鬼与玉妖」，恢复原版编队、铁鬼与玉妖联动和舞狮过热。通用与 SOLO 场地补上防坠保护，浊梦重排回位与出生点。

[完整更新说明](docs/RELEASE_NOTES_2.1.0.md)

## 功能

- 主菜单原生入口、键鼠与手柄操作、游戏内铃铛菜单。
- 测试场支持多目标测试，可按强度、战斗定位和家族筛选 109 种杂兵。进场按 F8 生成，按 F6 切换回血和锁血。铃铛可重选目标和调整能力，ESC 菜单提供角色和系统页。
- 练习模式提供 AI、回血／锁血、无伤／无敌与资源开关，按 F4 可隐藏或重新显示右上角面板。挑战模式记录战斗结果。
- 一决高下（对决）、血战到底（连战）、一夫当关（群战）；连战保留玩家阶段间状态。
- 自订挑战支持最多 5 连战或 5 目标群战，列表独立保存。
- 可配置轮回、敌人难度与技能；提供目标异常状态条、演武配装记忆、历史战报和原生结算界面。
- 独立的演武槽位命名空间、安装交易校验，以及回到正常游戏时的保存状态恢复。

## 获取与构建

这是 **2.1.4 源码仓库**。完整 MOD 安装包需要额外准备游戏资源、演武预设和匹配的 UE4SS。源码、组件编译及载荷暂存从这里开始。 [源码范围](docs/SOURCE_SCOPE.md)

浊梦结算配乐调用玩家本机的《赤黑诀别》。新增素材优先调用游戏原版资源或使用自制素材，见 [发行素材约定](docs/SOURCE_SCOPE.md#发行素材)。

仅检查源码与配置需要 Python 3.10+，无第三方 Python 依赖：

```sh
python tools/build.py check
python tools/data/generate_runtime_data.py --check
python tools/data/test_generate_runtime_data.py
python -m unittest discover -s tests -v
```

构建原生组件和安装器需要 Windows x64、MSVC、Windows SDK 与 .NET Framework。载荷暂存使用解压后的 2.0.3 发行包作为本地输入，并按当前发行清单校验脚本。 [发行清单](RELEASE_PROFILE.json)

- [构建说明](docs/BUILD.md)
- [完整发行包所需的本地输入](docs/LOCAL_INPUTS.md)
- [公开源码的范围](docs/SOURCE_SCOPE.md)
- [配置生成器](tools/data/README.md)

安装器源码保留了完整交易校验。请先完成本地组装，不要把 `src/installer` 当作可直接安装的成品目录。

## 兼容范围与保存边界

演武使用 52 处原版存点。Steam 覆盖 `1.0304629`（`CL-304629_JKS-17496`）、参考版 `CL-302256_JKS-17280` 和旧版 `CL-301524_JKS-17219`。Epic 保留参考版本，其他 Epic 构建须通过原生存档接口和地图索引校验。旧版安装可按现有记录覆盖升级并保留进度。 [构建说明](docs/BUILD.md)

Steam 的 `CL-302256` 和 `CL-304629` 支持自订 AI 压力。Epic 使用原版 AI 压力。

安装器优先复用已有可识别的 UE4SS，并保留其他 MOD 与加载器配置；没有前置时再安装随包提供的前置。不同前置布局或其他 MOD 的实际组合仍可能需要单独验证。

Custom AI pressure is available on Steam CL-302256 and CL-304629 with a compatible UE4SS. The installer checks native checkpoint functions and map indices for newer Epic builds. It reuses recognized loaders and preserves other mods and settings.

安装器由玩家选择本机游戏与账号，将演武数据放入该账号对应的独立目录；普通存档的原有密文槽块需要保持不变。运行时只在演武会话启用专用保存保护，退出后恢复正常保存流程。代码包含账号与宿主身份校验，无法确认时拒绝继续。

报告问题时请提供游戏版本、UE4SS 来源、模式、目标、场地和复现步骤，或从安装器导出脱敏诊断。 [贡献说明](CONTRIBUTING.md)

## 源码结构

```text
config/              最小互操作配置、挑战组合与场景设置
src/runtime/         UE4SS Lua 运行时与原生 UI 逻辑
src/runtime/release_210/  2.1.x 原版存点运行时清单与代码
src/save_barrier/    C++ 保存事务保护、provider 校验及合成测试
src/save_tool/       C++ 容器认证与暂存工具
src/installer/       C# 宿主与 PowerShell 安装交易
tools/               组件构建、数据生成与本地发行包组装
tests/               公开源码边界检查
```

## 许可

原创代码及原创配置采用 [MIT 许可](LICENSE)。第三方 JSON 头文件保留其原许可证；游戏名称、资源标识及所引用的资源不因出现在源码中而获得 MIT 授权。详见 [第三方说明](THIRD_PARTY_NOTICES.md)。本项目与游戏开发商、发行商无隶属关系。

欢迎提交问题和改进，参见 [贡献说明](CONTRIBUTING.md)。
