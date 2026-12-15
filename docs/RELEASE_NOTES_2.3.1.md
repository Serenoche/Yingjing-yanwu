# 影境演武 2.3.1

## 冥主第 15 层「灭法之法」

修复击败一名首领后，另一名首领也消失、战斗无法继续的问题。正式挑战和单层热身的两波战斗均已修复。

若首领意外离场且无法确认是否被击败，玩家可以先打完场上的敌人。随后会补回未确认击败的首领，每波最多尝试一次。已用时间和受伤记录保留。若再次异常离场，可从系统菜单退出，原有存点保留。

## 冥主挑战加时

仅调整浊梦「冥主」正式挑战。初始时间仍为 5 分钟，处决、杂兵击杀和普通层通关奖励不变。

| 触发条件 | 调整前 | 调整后 |
| --- | ---: | ---: |
| 完美格挡或完美闪避 | 1 秒 | 2 秒 |
| 精准处理红蓝光 | 3 秒 | 6 秒 |
| 整层无伤 | 30 秒 | 60 秒 |
| 单波首领层通关 | 35 秒 | 45 秒 |
| 双波首领层通关 | 50 秒 | 60 秒 |

精准处理红蓝光每次共加 6 秒。首领层在整层结束时结算一次，整层无伤可叠加。例如第 15 层「灭法之法」打完两波共获 60 秒通关奖励，整层无伤再加 60 秒。续档保留已获得的时间，后续战斗按新规则加时。

## 复活判定

修复黑魔伤、虚空华扇触发复活时，角色生命刚归零就被判负的问题。复活动作和回血期间，演武会等待复活结果。浊梦和自定义蓝图会保留存点，复活成功后可继续战斗。

复活未触发或次数已用完时，确认死亡后正常判负。限时挑战的超时规则不变。

## 浊梦续档

修复「冥主」和「浊使」部分存点在选择「继续挑战」后卡在空场、传送门无法开启的问题。

续档时仍会尝试恢复大招蓄力条。如果写入失败或读回的数值与目标不符，游戏会保留当时的蓄力进度并继续加载。大招可用次数、生命、杀气、暗源和药瓶等仍按存点校验。原有存档可以直接续打。

## English summary

Fixed a stall on Mingzhu floor 15 where defeating one boss could remove its partner. This applies to both waves in timed runs and warm-ups. If a boss disappears without a confirmed defeat, finish the remaining fight first. Only unconfirmed bosses return, at most once per wave. Elapsed time and damage still count.

In timed Mingzhu runs, perfect guards and dodges now grant 2 seconds each, or 6 seconds total for a precise response to a red or blue attack. Clearing a floor without taking damage grants 60 seconds. Boss floors now award 45 seconds for a single wave or 60 seconds for two waves, paid once per floor.

Fixed premature defeat during a revival from 黑魔伤 or 虚空华扇. Dream Palace and custom blueprints keep the checkpoint while revival is in progress. Confirmed deaths and time limits still apply.

Fixed an issue that could leave the arena empty when resuming a Dream Palace checkpoint. If the ultimate gauge cannot be restored, the game keeps its current value and continues loading. Available ultimate charges and other resources are still checked against the checkpoint.
