## 关键目录

### 我的代码

- 本 MOD（First Person Body）工作区: `C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod\garrysmod\addons\first-person_body`
- 血液模组（GHM PhysBlood，联调目标）: `C:\Users\CharleneHoo\Dev\Gmod-Charlene\GHM-PhysBlood`, 注意, 这是我 fork 的别人的项目, 其中有几个 `fpb` 开头的分支是我为 `GHM-PhysBlood` 做的关于本 MOD 作的适配

```
PS C:\Users\CharleneHoo\Dev\Gmod-Charlene\GHM-PhysBlood> git remote -v
mine    https://github.com/Charlenehoo/GHM-PhysBlood.git (fetch)
mine    https://github.com/Charlenehoo/GHM-PhysBlood.git (push)
origin  https://github.com/ky1001/GHM-PhysBlood.git (fetch)
origin  no_push (push)
PS C:\Users\CharleneHoo\Dev\Gmod-Charlene\GHM-PhysBlood> git branch -a
  fpb/compat-v2.1.17
  fpb/compat-v2.1.3
* fpb/exp-resolved-hit-v2.1.17
  main
  remotes/mine/fpb/compat-v2.1.17
  remotes/mine/fpb/compat-v2.1.3
  remotes/mine/fpb/exp-resolved-hit-v2.1.17
  remotes/origin/HEAD -> origin/main
  remotes/origin/main
```

### 官方参考

- Source 行为参考: `C:\Users\CharleneHoo\Dev\Gmod-reference\source-sdk-2013`
- GarrysMod 行为参考: `C:\Users\CharleneHoo\Dev\Gmod-reference\garrysmod`
- GarrysMod API Stub: `C:\Users\CharleneHoo\Dev\Gmod-reference\2026-11-22_19-12-58.lua`, 注意, 虽然它以 `.lua` 结尾, 但是它是一个文件夹
- GarrysMod 安装目录: `C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod`

### 其他 FPB 实现参考

- Enhanced ThirdPerson (参考了 camPos 与 shootPos 不一致时如何瞄准补偿): `C:\Users\CharleneHoo\Dev\Gmod\Enhanced ThirdPerson-2593095865\lua`
- First Person Body (参考了如何创建第一人称身体并同步动作): `"C:\Users\CharleneHoo\Dev\Gmod\First Person Body-3104967124"`
- Full Body First Person (未参考, FYI): `C:\Users\CharleneHoo\Dev\Gmod\Full Body First Person-246697182`
- Real Body (未参考, FYI): `C:\Users\CharleneHoo\Dev\Gmod\Real Body-3830248447`
- Enhanced Camera 2 (参考了载具 yaw lock): `C:\Users\CharleneHoo\Dev\Gmod\Enhanced Camera 2-2203217139`

### 其他兼容目标

- ARC9 Weapon Base 源码参考: `C:\Users\CharleneHoo\Dev\Gmod\ARC9 Weapon Base_2910505837`
- 手部动画: `C:\Users\CharleneHoo\Dev\Gmod\Garry's Mod Compliant Armature Layer-3727245204`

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

## 参考实现的第一人称取舍

| 实现                   | Body 与 Player 的关系                                                                                                   | camPos / shootPos 的关系                                                                                                                           | 避免穿模或错位的主要方法                                                                                |
| ---------------------- | ----------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------- |
| Source / GMod 原生     | 不显示第一人称身体，没有独立 Body                                                                                       | 基本一致                                                                                                                                           | 放弃显示身体                                                                                            |
| 参考 First Person Body | 不严格重合：独立 Body，会移动 Body/偏移方式避免头身遮挡                                                                 | 基本保持原生射击语义                                                                                                                               | 移动 Body、调整相机与姿态特判、park/NoDraw、阴影副本等                                                  |
| Full Body First Person | 重合：直接通过 `ShouldDrawLocalPlayer` 绘制 Player 本身                                                                 | 不一致：相机放到 Head1 附近（+Up 约 5 units），shootPos 仍原生                                                                                     | 缩小 Head1 子树隐藏头、移动相机、`fp_nearz`、用相机 trace 命中点解算 aim 并写回 cmd                     |
| Real Body              | 不严格重合：legs / arms / shadow 是独立的 `ClientsideModel` 副本；默认 `cl_back=14`、`cl_cut=16`，并有独立 pose/IK/偏移 | 不一致：`GetShootPos` 保持原生，但通过 `shootOff` 网络同步和 `EntityFireBullets` 改写有效子弹的 Src/Dir，把开火对齐到相机（最多 40 units、不穿墙） | 多副本分段绘制、custom clip plane、自动相机偏移搜索、IK/自定义姿态、改写 bullet source                  |
| 本项目                 | 严格重合：Body 与 Player 同模型、同位置、按相同骨骼索引复制姿势；Hands 只承担手部视觉                                   | 刻意不一致：camOrigin = eyes 附件（可选 forward offset），shootPos = 原生 `ply:EyePos()`                                                           | raw 视角预处理 → 相机 origin trace 到准星命中点 → 以真实 `ply:EyePos()` 解算 aim 并写 cmd；不改写子弹源 |

## 第一人称仿真原则

本项目**明确不采用 Real Body 的修改子弹源/修改 shootPos 的方法**。优先级如下：

1. 现实中人通过眼睛看：`camOrigin` 位于 `eyes` 附件（可加可选 forward offset）。
2. 现实中子弹从枪口/玩家真实射击位置出去：不修改子弹的 `Src`、`Dir` 或 `shootPos` 来迁就相机；接受“眼睛能看见，但枪线被挡住”的情况。
3. 现实中身体就在身体处：Body 与 Player 同模型、同位置、同姿势重合；不为避穿模整体后移 Body 或改拆成多个渲染副本（手部由 FpbHands 单独提供视觉是既有设计）。
4. 现实中人只有一种 FOV：世界、viewmodel、武器框架（含 ARC9）的 FOV 必须统一。
5. 现实中身体坐正时头无法扭到完全向后：载具中通过 raw yaw clamp 限制转头（EC2 风格，默认 ±65°，可配置）。

当 `camPos != shootPos` 时，修正方式是：

```text
相机 origin → 沿相机准星方向 trace 得到 hitPos
→ 用 (hitPos - ply:EyePos()):Angle() 解算 aimAngles
→ 写入 cmd 的 view angles
```

不是移动子弹起点或改写子弹方向。载具中的 raw yaw clamp 在 AimCompensation 之前，只处理 raw 输入。

## 提交规范

conventional: 如 `chore(AGENTS): 添加了提交规范`

## 测试规范

不做纯 lua 环境的 mock 测试, 所有测试由用户在 GarrysMod runtime 中进行

## LuaLS 检查

- 使用 VS Code 扩展 `sumneko.lua` 自带的 `lua-language-server.exe`（当前为 3.19.4）。可用 `code --locate-extension sumneko.lua` 定位扩展目录，可执行文件在 `server/bin/lua-language-server.exe`。
- 项目根目录的 `.luarc.json` 是唯一配置来源；其 `workspace.library` 指向当前 GMod API stub，`$schema` 指向仓库内的 `schema/LuaLS/vscode-lua/master/setting/schema.json`。不要用临时配置或用户级 VS Code 配置代替项目配置。
- 修改 Lua 代码后运行全项目诊断（PowerShell 示例）：

  ```powershell
  $ls = '<lua-language-server.exe 路径>'
  $out = Join-Path $env:TEMP 'fpb-luals.json'
  & $ls '--check=<仓库绝对路径>' --configpath=.luarc.json --checklevel=Hint --check_format=json --check_out_path=$out --logpath=(Join-Path $env:TEMP 'fpb-luals-log')
  ```

  随后读取 `$out`（按文件列出 diagnostics）。有问题时退出码为 1，0 条时为 0。

- 目标保持全项目 0 条诊断；若因故保留诊断，必须在答复中说明具体 `code` 和原因。
- 同时用 `luac -p` 检查修改过的 Lua 文件，并运行 `git diff --check`。
- 第三方 MOD 注入到 GMod 基础类型上的字段集中声明在仓库根目录的 `Type.lua`（`---@meta`），不要在业务文件里重复注入。
- LuaLS 不知道 `IsValid(nil)` 返回 `false`；对可能为 nil 的实体，用 `foo and foo:IsValid()` / `not foo or not foo:IsValid()` 的形式做 nil 收窄，而不是 `IsValid(foo)`。
- LuaLS 诊断不能替代 GarrysMod runtime 测试；运行时行为仍由用户在游戏中验证。

## 实验分支约定

后续实验性功能必须新开 Git 分支开发，不要直接在主分支上实验；验证通过并经用户确认后再合并回 `main`。
