# 参考资料与本机路径

日期：2026-12-26

这些是当前机器上的参考源码／参考 MOD 路径，不是运行时依赖，也不是必须支持的兼容清单。参考实现只用于理解机制、比较取舍或寻找思路；不要求逐行复刻，也不移植与当前项目定位冲突的特判。

## 官方与引擎

- Source 行为参考：`C:\Users\CharleneHoo\Dev\Gmod-reference\source-sdk-2013`
- GarrysMod 行为参考：`C:\Users\CharleneHoo\Dev\Gmod-reference\garrysmod`
- GarrysMod API Stub：`C:\Users\CharleneHoo\Dev\Gmod-reference\2026-11-22_19-12-58.lua`。它虽然以 `.lua` 结尾，实际是文件夹。
- GarrysMod 安装目录：`C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod`

## 我的代码与工作区

- First Person Body 工作区：`C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod\garrysmod\addons\first-person_body`
- GHM PhysBlood 联调 fork：`C:\Users\CharleneHoo\Dev\Gmod-Charlene\GHM-PhysBlood`
  - `mine`：`https://github.com/Charlenehoo/GHM-PhysBlood.git`
  - `origin`：`https://github.com/ky1001/GHM-PhysBlood.git`（`no_push`）
  - 相关分支：`fpb/compat-v2.1.17`、`fpb/compat-v2.1.3`、`fpb/exp-resolved-hit-v2.1.17`
- 本地 addon 同步工具：`C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod\garrysmod\addons\tools\sync_gmod_addons.py`

## 第一人称实现参考

- Enhanced ThirdPerson（参考了 camPos 与 shootPos 不一致时如何瞄准补偿）：`C:\Users\CharleneHoo\Dev\Gmod\Enhanced ThirdPerson-2593095865\lua`
- First Person Body（参考了如何创建第一人称身体并同步动作）：`C:\Users\CharleneHoo\Dev\Gmod\First Person Body-3104967124`
- Full Body First Person（未参考，FYI）：`C:\Users\CharleneHoo\Dev\Gmod\Full Body First Person-246697182`
- Real Body（未参考，FYI）：`C:\Users\CharleneHoo\Dev\Gmod\Real Body-3830248447`
- Enhanced Camera 2（参考了载具 yaw lock）：`C:\Users\CharleneHoo\Dev\Gmod\Enhanced Camera 2-2203217139`

## 当前联调目标

- ARC9 Weapon Base 源码参考：`C:\Users\CharleneHoo\Dev\Gmod\ARC9 Weapon Base_2910505837`
- 手部动画／GCAL：`C:\Users\CharleneHoo\Dev\Gmod\Garry's Mod Compliant Armature Layer-3727245204`
  - 当前只联调 GCAL 活动轨道；原版 VManip Base 暂不兼容，见 [known-issues.md](known-issues.md)。
- Dynamic Landing：`C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod\garrysmod\addons\9-Dynamic Landing`
  - 翻滚动画可保留；其 custom camera system 与 FPB 争夺最终视角，当前方案是关闭其自定义相机。

## 后续 movement 参考候选

以下两项只是实现自研移动模块时的思路／代码参考，**当前未接入，也不作为外部移动权威**。两者都写了自己的镜头或视角逻辑，不能原样与 FPB 叠加。

- TacMove：`C:\Users\CharleneHoo\Dev\Gmod\TacMove-3000761677`
  - 可参考的方向：跳跃／落地处理、移动与体力反馈、镜头及 viewmodel 修正。
  - 源码同时包含 `CreateMove`、`CalcView`、`CalcViewModelView`、`SetupMove` 等写入，应按“参考算法和交互，不直接作为权威”处理。
- Tarkov Movement：`C:\Users\CharleneHoo\Dev\Gmod\Tarkov Movement`
  - 当前本地对应 MOD 处于禁用；可参考 lean／自由观察、移动速度控制、体力／状态惩罚，以及 `SetupMove` 的速度修改。
  - 其客户端源码包含 `CalcView`、`CreateMove` 的视角／鼠标写入和 `EyeAngles` 临时替换，不能与 FPB 的相机和瞄准权威同时裸装。

## 使用约定

- 找参考源码先看本文，不再把长路径清单塞进 `AGENTS.md`。
- 参考实现不等同于兼容承诺；新增第三个写入同一相机或视角语义的模组前，先按 [project-positioning.md](project-positioning.md) 讨论边界。
- 新的 movement 参考或实际自研模块落地后，在对应章节补充“参考什么／不照搬什么”。
