# 影境演武 2.3.0

## 剧院 · 12 月 12 日更新

从「影境演武」进入「浊梦」下方的「剧院」。本次沿用 **2.3.0** 版本号。此前已安装 2.3.0 的玩家，请重新下载本页安装包并覆盖升级。

| 演示模式 | 操作 |
| --- | --- |
| 招式演示 | 选择场地后单独操控主角，适合拍摄动作和配装。 |
| 杂兵演示 | 先选杂兵和场地，进场按 **F8** 召唤，最多 6 个。**F6** 更换待召唤目标，**F9** 切换场上单位，**F5** 开关选中单位的 AI，**F10** 清除选中单位。 |
| 首领演示 | 先选首领和场地，**F2** 选择招式或自由对战，**F5** 开始演出，**F6** 更换首领并重新载入。若当前场地与新首领冲突，会切换到对应的默认场地。 |

剧院保留受击反馈，主角和敌人不会因普通攻击损失生命。仓库开放武器和装备，精纯杀气、暗源等资源可反复使用。

- **F3** 在正常速度、半速、四分之一速和十分之一速之间切换。
- **F7** 立即定格，保留黑色转场。进入拍照后，轻点 **P** 推进一小步，长按持续慢放，松开再次暂停。可用手柄调整镜头，或按住鼠标右键拖动、按住 **G** 移动鼠标。按 **Esc** 返回。
- **F4** 在杂兵和首领演示中切换处决。磷火意识、彭猛、毕峰和玉鼎会循环使用互动处决的起手招式，按游戏提示互动即可。再次按 **F4** 关闭循环，当前动作结束后首领待机。其他可处决的首领需要靠近后按处决键。

剧院使用专属背景和题字。测试场、练习模式、挑战模式的总览页也恢复了原有艺术字。

## 配装记忆

在演武中调整装备后，关闭原版 **Esc 系统菜单** 即可记录当前武器、影武、饰品和药品栏。切换标签或从子页返回不会保存，装备栏有变化时才写入文件。

## 招式练习

- 进入「练习模式 → 对决」后按 **F2** 打开选招页。选招期间会隐藏右上角的练习菜单，关闭页面后沿用原来的 **F4** 显示设置。左侧显示当前首领，右侧可以切换「单招」和「连招」，向下滚动可查看全部可练招式。
- 选中一招后，首领会在收招且冷却结束后重复出招。按 **F5** 可暂停或继续出招。要恢复自由对战，再按 **F2** 选择「停止招式练习」。
- 列表按当前首领可用的招式显示红光、蓝光、黑光、大招及无法防御、无法闪避等标记。光色有触发条件时会附上提示。
- 练习模式默认开启敌方锁血和玩家无伤，保留受击反馈。**F6** 可切换敌方锁血，**F7** 可切换玩家防护。启用「无伤」挑战限制时，玩家防护沿用该限制。
- 练习和挑战战后选择「更换目标」，会打开与场内铃铛相同的演武设置总览。在总览点「确认更换」才会应用更改，直接返回可保留原配置。

## 造梦蓝图

- 在「影境演武 → 浊梦 → 造梦 → 编排当前蓝图」设置玩家轮回。它对整张蓝图生效，默认为 3。
- 选择楼层后，进入「编排第 N 层 → 敌人轮回」。每层可以独立设置 0～6 轮回，该层所有波次使用同一个值。新建楼层默认 3 轮回，互换楼层时轮回随编排一起移动。
- 离线编辑器也支持逐层编排。游戏与编辑器可以互相导入分享种子。
- 导入旧蓝图时，各层沿用种子原有的敌人轮回。已有续打进度仍可读取。修改某一层的轮回会生成独立的挑战记录。

## 安装与升级

退出游戏并等待平台同步完成，将 Windows x64 安装包完整解压到游戏目录外的新文件夹。打开「影境演武安装器.exe」，选择游戏位置和存档账号，点击「检查安装」，然后安装或覆盖升级。建议使用随包的 UE4SS 4.0.0，保留较旧的前置可能影响剧院拍照中的鼠标控制和 **P** 键推进。安装完成后从游戏平台正常启动即可。

## English summary

**Theater** is now available below Dream Palace. Play solo, summon enemies, or stage a boss move. Press **F3** to change speed and **F7** to freeze the action for a photo. Tap **P** to advance a little or hold it for slow motion. Release to pause again. Hold the right mouse button or **G** while moving the mouse to aim the camera. Press **Esc** to return.

This update keeps the **2.3.0** version number. If you installed the earlier build, download the updated archive and run the installer again. The bundled UE4SS 4.0.0 is recommended for photo controls.

Press **F2** during a Practice duel to repeat one of the current boss’s attacks or combos. The practice HUD hides while you choose a move and returns to its previous setting when you close the selector. After a fight, **Change Target** opens the same setup overview as the arena bell.

Closing the in-game **Esc** system menu now remembers your equipped weapons, accessories and medicines. Dream blueprints also let you choose the player’s cycle for the entire run and the enemy cycle for each floor. Existing blueprints retain their difficulty and saved progress.
