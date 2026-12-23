## 关键目录

本 MOD（First Person Body）工作区: `C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod\garrysmod\addons\2-dev-first-person_body`
血液模组（GHM PhysBlood，联调目标）: `C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod\garrysmod\addons\steam-blood-GHM PhysBlood (GPU Fluid Blood Pools, Kubelka-Munk PBR & Spatter)-3824094759`
First Person Body 参考 MOD（Steam 3104967124，当前已禁用）: `C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod\garrysmod\addons\0-disabled\0-steam-framework-First Person Body-3104967124`
Full Body First Person 旧参考 MOD: `C:\Users\CharleneHoo\Dev\Gmod\Full Body First Person-246697182\916925021437666472_legacy.bin`
ARC9 Weapon Base 源码参考: `C:\Users\CharleneHoo\Dev\Gmod\ARC9 Weapon Base_2910505837`
Enhanced ThirdPerson 瞄准补偿参考: `C:\Users\CharleneHoo\Dev\Gmod\Enhanced ThirdPerson-2593095865\lua`
Source 行为参考: `C:\Users\CharleneHoo\Dev\Gmod-reference\source-sdk-2013`
GarrysMod 行为参考: `C:\Users\CharleneHoo\Dev\Gmod-reference\garrysmod`
GarrysMod API Stub: `C:\Users\CharleneHoo\Dev\Gmod-reference\2026-11-22_19-12-58.lua`, 注意, 虽然它以 `.lua` 结尾, 但是它是一个文件夹
GarrysMod 安装目录: `C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod`

## 项目目标

本项目是对 First Person Body（第一人称身体）的一个针对性实现，用于解决第一人称显示身体时的经典“不可能三角”：

- 显示身体
- 保持 Player 与 Body 骨架/世界位置重合
- 保持 camPos 与 shootPos 一致

Source/GMod 原生放弃了显示身体；参考 First Person Body 通过移动 Body 等方式放弃了 Player 与 Body 的严格重合；本项目选择保留 Player/Body 重合与血液等世界空间效果的真实位置，放弃 `camPos == shootPos`，并通过瞄准补偿绕开这一限制。

核心目标：

- 为 LocalPlayer 提供与玩家同模型、同骨骼姿势的客户端 Body，避免为了相机避让头/身而移动 Body，导致血液、贴花等世界空间效果与玩家或可见身体错位。
- 相机原点使用 `eyes` 附件叠加 forward offset；射击原点仍使用真实的 `ply:EyePos()`，允许 `camPos != shootPos`。
- 在 CreateMove 中从相机原点追踪到相机准星命中点，再以 `ply:EyePos()` 为射击原点解算 aim angle 并写入 cmd，使实际弹道与准星看到的目标一致；该方案的灵感来自 Enhanced ThirdPerson。
- 通过手骨边界、FpbBody/FpbHands 生命周期、可见性事件和公共 API，使血液等外部消费者能够把效果映射到真实的可视实体和骨骼上，而不是显示在半空。
- 参考 First Person Body 仅作为身体显示、骨骼同步和兼容逻辑的参考；Enhanced ThirdPerson 仅作为 hitpos 瞄准补偿的参考。项目不要求逐行复刻参考 MOD，也不移植与当前取舍冲突的历史特判。
- 分阶段补齐次要逻辑（状态抑制、身体视觉状态、阴影、手部/第三方兼容等），但不得在未明确讨论的情况下牺牲核心取舍：身体与 Player 对齐、世界空间命中位置真实、camPos/shootPos 有意分离。

决策约束：

- `camPos != shootPos` 是本项目的刻意设计，不能用“SSOT 统一”为理由强行合并。
- 任何要移动 Body、修改相机原点或改变射击原点语义的方案，都必须先说明它如何影响“血液不悬空”和 Player/Body 对齐。

## 提交规范

conventional: 如 `chore(AGENTS): 添加了提交规范`

## 测试规范

不做纯 lua 环境的 mock 测试, 所有测试由用户在 GarrysMod runtime 中进行

## 实验分支约定

后续实验性功能必须新开 Git 分支开发，不要直接在主分支上实验；验证通过并经用户确认后再合并回 `main`。
