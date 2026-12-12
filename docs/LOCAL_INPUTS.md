# 2.1.x 本地构建输入

## 暂存原版存点运行时

将有权使用的 2.0.3 发行包完整解压到 `local-inputs/YingjingYanwu-2.0.3`。暂存器读取 `PackageManifest.json` 确认基础版本，从原版存点载荷读取专用预设。组装安装包时从同一发行包校验并复制共用加载器、素材及其配套文件。预设是演武构建输入，与玩家的普通存档分别管理。

准备五张菜单背景和剧院题字。可通过 `--menu-backgrounds` 指定背景目录，题字默认取自与背景目录同级的 `CheckpointMenuTitles`，也可用 `--menu-titles` 单独指定。

```text
local-inputs/
  YingjingYanwu-2.0.3/
    PackageManifest.json
    NativeEnemyRuntime/
      CheckpointPayload/
      Payload/
      PayloadHashes.json
  ArenaMenuBackgrounds/
    arena-background-character.png
    arena-background-target.png
    arena-background-theater.png
    arena-background-scene.png
    arena-background-music.png
  CheckpointMenuTitles/
    MenuTitleTheater.png
```

```powershell
python tools/build.py checkpoint-210 --base-release "local-inputs/YingjingYanwu-2.0.3" --output build/checkpoint-210
```

暂存器按运行时清单校验 Lua、背景和题字，生成 52 场的原版存点预设和运行时脚本。仅验证脚本与场地配置时，可改用 `--base-presets <StockArenaPresets.json>`，省略贴图目录。输出目录需要使用新路径。完整命令和编译步骤见 [2.1.0 构建说明](BUILD.md#210-运行时暂存)。

## 组装安装包

2.2.0 冥主群战沿用测试定版的 MIE 攻击名额实现。将同版本的 `catalog.lua`、`attack_runtime.lua`、`attack_slots.lua` 放入 `local-inputs/MingzhuAI/`。组装时会验证三份文件的 SHA-256 并纳入演武载荷，由冥主波次管理其生效范围和释放。无需在游戏里另外启用 MIE。

- 使用暂存的预设重新编译原生保存保护，将原生组件清单和安装器宿主一起传给 `tools/assemble_checkpoint_210.py`。
- 安装包还需要经审核的 UE4SS、本地图片及地图、专用预设和配套原生组件。沿用基础发行包中的文件前，应核对清单、适配范围和分发授权。原有题字（包括 `MenuTitleArena.png` 和 `MenuTitleModFeatures.png`）沿用基础发行包，剧院题字由暂存器补入。
- 浊梦结算音乐调用玩家本机的 Wwise 事件。背景、题字及其他外部素材的使用范围见 [发行素材约定](SOURCE_SCOPE.md#发行素材)。
- 2.2.0 正式版的冥主资源、演武规则及浊梦回气已合并。将 `config/ArenaCore.json` 列出的 `PBZArenaCore.pak`、`.utoc`、`.ucas` 三个文件放在 `local-inputs/ArenaCore/`。
- 异常状态条使用 `local-inputs/ArenaComponents/` 下的 `PBZArenaStatusHudR4` 和 `PBZArenaHudDataR4` 两组容器，各含 `.pak`、`.utoc` 和 `.ucas`。组装器校验文件的 SHA-256。

`local-inputs/`、`build/` 和 `dist/` 均为被 Git 忽略的本地目录。游戏程序应留在游戏安装目录。普通存档、账号信息、诊断、预设、素材和构建产物均属本地数据。

安装器使用 `config/ArenaComponents.json` 与 `config/MingzhuAssets.json` 中的历史文件哈希识别旧版分散资源，支持覆盖安装和恢复。
