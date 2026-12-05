# 影境演武 2.2.2

## 修复

- 修复通用场地群战中大师兄临时编组导致的闪退。参战首领各自接战，移植的剑阵随从暂时停用。
- 修正炎茹空中大招的俯冲和收招后撤落点。落点贴边、越界或下方没有可用地面时，会改到场内可达位置。
- 修复浊梦开战前个别敌人丢失 AI 控制器后卡住的问题。优先恢复原控制器，必要时改用安全点重刷，确认接战后开始计时。适用于正式挑战、单层热身和蓝图。

## 中英文切换

演武跟随游戏内的界面语言。把界面语言设为英语并返回标题页后，可从 **Yingjing Yanwu** 进入英文菜单。测试场、练习、挑战、浊梦和造梦的主要界面已支持英文。场地名经过审校，长名会按可用宽度缩放。安装器、部分长文案及诊断信息仍为中文。

## UE4SS 与升级

安装包随附 UE4SS 4.0.0。点击「检查安装」可查看检测到的现有版本，并选择保留现有可用的 UE4SS，或使用随包版本。选择更换时，安装器会备份被替换的前置文件与配置，并保留其他 MOD 文件和存档。备份位于所选账号的 `IntegratedMenu/Backups`。

退出游戏、等待平台同步，把完整 ZIP 解压到游戏目录外。打开「影境演武安装器.exe」，选择游戏位置和存档账号，检查安装后覆盖升级。

## English summary

This update fixes a crash involving the Chief Disciple in group battles, Yanru's out-of-bounds landing, and Dream Palace waves that could stall before combat. Set the game's interface language to English and return to the title screen to open **Yingjing Yanwu** in English. The installer offers a choice between keeping a compatible UE4SS installation and using the bundled UE4SS 4.0.0. Some installer and diagnostic text is still in Chinese.
