# Fpb 命名约定与每帧数据时序

日期：2026-12-26

本文记录重构后的命名约定、SSOT 边界，以及各 hook 在单帧内的数据读取/写入时机。

## 1. 命名约定

### 1.1 我们自己的概念统一使用 `Fpb` 前缀

引擎原生名称保持不变，例如 `EyePos`、`EyeAngles`、`CalcView`、`CalcViewModelView`、`GetHands`、`GetBoneMatrix`。由本项目创建的概念统一使用 `Fpb` 前缀：

| 旧名称 | 当前名称 | 说明 |
|---|---|---|
| `EyeOrigin` | `FpbCameraOrigin` | 相机原点：`eyes` 附件位置 + 沿相机 forward 的 offset |
| `ViewState` | `FpbViewState` | 最终 `GM:CalcView` 返回的 origin / angles / fov 快照 |
| `RawViewPreprocessor` | `FpbRawViewPreprocessor` | CreateMove 的载具 raw yaw 限制 stage |
| `AimCompensation` | `FpbAimCompensation` | 消费前序 raw 角度的相机角度状态与 aim 补偿 |
| `CalcView` | `FpbCalcView` | `CalcView` hook 的组合逻辑 |
| `ViewModelView` | `FpbViewModelView` | `CalcViewModelView` hook 的组合逻辑 |
| `FovSync` | `FpbFovSync` | `viewmodel_fov` 与 `fov_desired` 同步 |
| `Body` | `FpbBody` | Body ClientProp 生命周期、手骨隐藏、骨骼同步 |
| `Hands` | `FpbHands` | 独立 Hands ClientProp 生命周期与同步 |
| `FirstPersonBodyConfig` | `FpbConfig` | 组合配置 |
| `BodyConfig` | `FpbBodyConfig` | Body 子配置 |
| `CameraConfig` | `FpbCameraConfig` | Camera 子配置 |

文件同样使用 `fpb_` 前缀：

```text
client/fpb_config.lua
client/body/fpb_body.lua
client/hands/fpb_hands.lua
client/camera/fpb_camera_origin.lua
client/camera/fpb_aim_compensation.lua
client/camera/fpb_calc_view.lua
client/camera/fpb_view_model_view.lua
client/camera/fpb_fov_sync.lua
client/camera/fpb_view_state.lua
```

`FpbCameraOrigin` 不再叫 `EyeOrigin`，因为它的语义不是玩家实体的 `EyePos()`，而是：

```text
fpb_debug_native_camera_origin = 0:
  eyes 附件位置 + camAngle:Forward() * fpb_eye_origin_forward_offset

fpb_debug_native_camera_origin = 1:
  ply:EyePos() + camAngle:Forward() * fpb_eye_origin_forward_offset
```

其中 `fpb_eye_origin_forward_offset` 默认 `0`，可为负数表示反方向偏移；两种相机基点下都生效。
调试值 `1` 把相机基点设为真实的射击原点 `ply:EyePos()`，但不会关闭前向 offset。
`FpbCalcView:Calculate`
另提供 `fpb_camera_znear` 与 `fpb_camera_zfar`（默认均为 `0`，表示沿用传入值；正数覆盖传给
gamemode 的对应近/远裁剪距离）。

公共入口和 convar 继续使用已有前缀：

- 全局 API：`FirstPersonBody`
- hook ID：`FirstPersonBody.*`
- convar：`fpb_max_pitch_up`（默认 80，抬头限制）
- convar：`fpb_max_pitch_down`（默认 70，低头限制）
- convar：`fpb_crouch_max_pitch_up`（默认 80，蹲下时抬头限制）
- convar：`fpb_crouch_max_pitch_down`（默认 35，蹲下时低头限制）
- convar：`fpb_aux_view_cull_distance`（默认 32，辅助视图与主视图相机位置差的剔除阈值，单位为 units）
- convar：`fpb_eye_origin_forward_offset`（默认 0，正负方向偏移）
- convar：`fpb_camera_znear`（默认 0，0 继承；正数覆盖）
- convar：`fpb_camera_zfar`（默认 0，0 继承；正数覆盖）
- convar：`fpb_body_shadow`（默认 1；active 时借用 Player 自身阴影，对应临时 `cl_drawownshadow`）
- convar：`fpb_vehicle_yawlock`（默认 1；载具内限制 raw yaw）
- convar：`fpb_vehicle_yawlock_max`（默认 65，范围 5–180；载具内相对身体中心的最大偏转角）

### 1.2 刻意保留的差异

以下不一致是有意设计，不应合并成一个值：

- 相机原点（`FpbCameraOrigin` / `FpbViewState.origin`）≠ 射击原点（`ply:EyePos()`）
- 相机角度（`FpbAimCompensation` 的 `_cameraAngles`）≠ 写入 `cmd` 的 aim 角度（`aimAngles`）
- `_lastAimAngles` 保存上一帧 aim 角度，用于计算鼠标增量
- 其他插件写入 `cmd` 的角度会进入上述差分；Tarkov Movement 的增量式抖动在两种 hook 顺序下都
  能保留，详见 [CreateMove 兼容性](create-move-compatibility.md)
- 逻辑相机 pitch 由 `FpbAimCompensation` 在更新 `_cameraAngles.p` 时按非对称的
  `fpb_max_pitch_up` / `fpb_max_pitch_down` 限制；后续计算出的 aim 角度不套用这个限制。
  `FpbRawViewPreprocessor` 不再夹取脚上的 cmd pitch
- 蹲下使用独立的 `fpb_crouch_max_pitch_up` / `fpb_crouch_max_pitch_down`。当前生效的上下限按
  `GetCurrentViewOffset()` 在站立与蹲下 view offset 之间的比例连续插值，因此蹲下过程会把已经在
  站立限位内的视角逐渐压到蹲下限位，站起只放宽范围，不会自动把视角抬回原处
- `viewmodel_fov` 强制同步到 `fov_desired`，但两套 FOV 原本是不同引擎概念
- Body 骨架来自玩家骨骼，Hands 骨架来自 `Player:GetHands()`

## 2. 当前 SSOT

| 概念 | 唯一来源 |
|---|---|
| 相机角度状态 | `FpbAimCompensation._cameraAngles` |
| 手骨边界 | `FpbHandBoneSet`（`body/fpb_hand_bones.lua` 从 Hands 两分支 + Body 最浅同名 boundary 推导的子树闭包） |
| 相机原点 | `FpbCameraOrigin:Get(ply, cameraAngles)` |
| 最终 CalcView 姿态 | `FpbViewState`（由 `FpbCalcView` 在 `GM:CalcView` 返回后写入） |
| 射击原点 | `ply:EyePos()`（引擎玩家眼位，刻意不同于相机原点） |
| 射击角度 | CreateMove 内由相机射线命中点推导出的 `aimAngles`，写入 `cmd:SetViewAngles` |
| Body 姿势 | `ply` 的同索引骨骼矩阵 |
| Body 手骨隐藏 | 正常模式：`ManipulateBoneScale(bone, Vector(nan,nan,nan))` 并跳过同步；载具模式：恢复 scale 并同步全部骨骼 |
| Hands 姿势/实体变换 | `Player:GetHands()` 实体及其骨骼矩阵 |
| FOV 一致性 | `FpbFovSync`：同步 `viewmodel_fov` cvar；对 ARC9 包装 `GetViewModelFOV()`，对 Tool Gun 同步 `weapon.ViewModelFOV` |
| 客户端 ConVar 定义 | `FpbConfig.ConVars`（`fpb_config.lua`）：名称、默认值、存档、help、范围；统一通过 `FpbConfig.GetConVar(name)` 获取/创建 |
| 手动 hull 偏移 | `FpbConfig.ConVars` 的 `fpb_hull_offset_x/y/z`（userinfo）+ `shared/fpb_hull_offsets.lua`；每个 Player 的基线保存在 `ply:GetTable()` 的 `fpbHullOffsetBase*` 字段 |

## 3. 每帧数据时序

### 3.1 顺序总览

```text
客户端 Think / 帧逻辑
  └─ FpbBody:Ensure / FpbHands:Ensure（创建 ClientProp，挂 BuildBonePositions 回调）

CreateMove（输入/预测阶段）
  ├─ FpbRawViewPreprocessor:Process(cmd, ply)
  │    └─ 仅载具中：以渲染身体中心（pod 0，其余 90）夹紧 yaw 到 ±fpb_vehicle_yawlock_max
  └─ FpbAimCompensation:OnCreateMove(cmd)
       ├─ 读取 cmd:GetViewAngles()，与 _lastAimAngles 的差分作为鼠标增量
       ├─ 更新 _cameraAngles；按当前蹲伏比例插值站立／蹲下上下限，再夹相机 pitch
       ├─ 用上一帧 FpbViewState 的 origin/angles 做相机射线
       ├─ 用 ply:EyePos() 和射线命中点计算 aimAngles
       ├─ aimAngles 可按视差补偿超出相机 pitch 限位，不按 raw pitch 夹取
       ├─ 可选 aim smoothing 后用 cmd:SetViewAngles(outputAimAngles)
       └─ 更新 _cameraAngles / _lastAimAngles

View setup（渲染前，早于 Render Hook Order）
  ├─ GM:CalcView（由 FpbCalcView 包装）
  │    ├─ 读 _cameraAngles
  │    ├─ FpbCameraOrigin:Get(ply, cameraAngles) 得到相机原点
  │    ├─ 调用当前 gamemode 的 GM:CalcView（内部可再调 weapon/player/drive 等）
  │    └─ 将最终 view.origin / view.angles / view.fov 写入 FpbViewState
  └─ GM:CalcViewModelView（由 FpbViewModelView 包装）
       ├─ 读 FpbViewState 当前帧最终 origin
       ├─ 用同一 origin 修正 eyePos/oldEyePos
       └─ 调用当前 gamemode 的 GM:CalcViewModelView

Render Hook Order（主渲染）
  ├─ GM:RenderScene                         ← 我们在 FpbRepresentation:SyncBody/SyncHands 中处理 Body/Hands 变换
  ├─ GM:PreDrawSkyBox / DrawWorld / ...
  ├─ GM:PreDrawViewModels
  ├─ PreDrawViewModel / 原生 viewmodel 绘制 / PostDrawViewModel
  ├─ PreDrawPlayerHands / 原生 hands 绘制 / PostDrawPlayerHands
  ├─ RenderScreenspaceEffects
  ├─ HUD / PostRender

下一帧 CreateMove
  └─ 读取上一帧 CalcView 留下的 FpbViewState
```

`GM:CalcView` 和 `GM:CalcViewModelView` 不在 GMod 的 Render Hook Order 表中，它们发生在视图设置阶段，早于 `GM:RenderScene`。GMod 的 Render Hook Order 表顺序是：`RenderScene` → 天空盒/世界 → `PreDrawViewModels` → viewmodel 相关 hooks → 手部 hooks → 屏幕空间效果/HUD/`PostRender`。

### 3.2 各数据对象的读写时机

| 时机 | 读取 | 写入 |
|---|---|---|
| `CreateMove` | 上一帧 `FpbViewState`、`cmd:GetViewAngles()`、`ply:EyePos()` | `_cameraAngles`、`_lastAimAngles`、`cmd` aim 角度 |
| `GM:CalcView` | `_cameraAngles`、`FpbCameraOrigin`、引擎原始 `origin` | 当前帧 `FpbViewState` |
| `GM:CalcViewModelView` | 当前帧 `FpbViewState.origin`、引擎 `eyePos/oldEyePos` | viewmodel 位置返回值（交给 GM 链） |
| `GM:RenderScene` | `origin/angles`（实际渲染视图）、`Player:GetHands()` | Body entity transform、Hands entity transform |
| DrawWorld / BuildBonePositions | player 骨骼、`Player:GetHands()` 骨骼 | Body/Hands ClientProp 的骨骼矩阵；普通情况下的 FpbHands 姿势 |
| PostDrawPlayerHands（仅 GCAL 活动时） | 源 `Player:GetHands()` 已完成本帧动画的骨骼矩阵 | 同一个 FpbHands 的姿势，并手动绘制一次 |
| 下一帧 `CreateMove` | 上一个 `GM:CalcView` 写入的 `FpbViewState` | 下一轮 aim 计算 |

## 4. 检查后的时序结论与风险

### 4.1 当前正确的部分

- `GM:CalcView` 在 `GM:CalcViewModelView` 之前执行，因此 `FpbViewModelView` 可以读取当前帧 `FpbViewState`。
- `GM:CalcView` 的结果写入 `FpbViewState` 后，`CreateMove` 下一帧读取；这是一个明确的“上一帧相机快照”，不再依赖隐式 `EyePos()`。
- `GM:RenderScene` 在 Render Hook Order 中位于 `PreDrawViewModels` 和所有 viewmodel/hands 绘制 hooks 之前，因此 `FpbRepresentation:SyncBody`（由 `App:_SyncBody` 委托）设置的 Body transform 在本帧后续 `DrawWorld` 的 `BuildBonePositions` 之前已经就绪。
- Hands active 时 Body 隐藏 `FpbHandBoneSet` 推导的完整 Body 子树（含 BodyExclusive），只更新其余索引；Hands 不 active 时恢复操作过的 scale、同步全部骨骼，同时清空 `FpbHands`。

### 4.2 仍需要注意的时序点

1. **`RenderScene` 可以被多次调用**

   GMod 文档说明渲染 hooks 可能因 render target、反射、`render.RenderView` 等被调用多次。`GM:RenderScene` 位于 Render Hook Order 最上方，因此不能假设它只对应主视图。

   当前 `FpbViewState` **只在 `FpbCalcView` 中写入**，不再在 `RenderScene` 中更新，避免 render.RenderView 的额外视图污染下一帧 CreateMove 的相机快照。

   但 `FpbRepresentation:SyncBody` / `SyncHands`（由 `App:_SyncBody` / `App:_SyncHands` 委托）仍在 `RenderScene` 中执行。若其他渲染流程在主场景绘制前调用 `render.RenderView`，Body/Hands 的 transform 可能被额外视图的 origin/angles 覆盖。这是现有代码仍存在的时序风险，后续如果要支持 render target / 镜子 / 监视器应增加“主视图判定”或把 `SyncBody` 从 `RenderScene` 移到只针对主视图的阶段。

2. **FpbHands 的取姿势时机与 GCAL 延后刷新**

   普通情况下，`FpbHands` 仍是在 DrawWorld 阶段绘制的 ClientProp，`BuildBonePositions` 会显式调用
   源 `Player:GetHands():SetupBones()`，在原生 hands 绘制之前主动取得当前姿势。原生 hands 和 GCAL
   则在后面的 viewmodel／hands 阶段绘制，其中 GCAL 还会用 `SetBoneMatrix` 改写 VM 或源 hands 的骨骼。

   为了处理这种晚写入，`FpbHands:PrepareDraw` 在检测到 GCAL 有非 `legs` 的活动轨道、且当前武器
   最近一帧走过 `PostDrawPlayerHands` 时，会取消该帧的 DrawWorld 自动绘制。
   `App:_DrawHandsAfterPlayerHands` → `FpbHands:DrawAfterPlayerHands` 随后在原生 hands 绘制之后，
   从源 hands 的当前缓存复制完整 `VMatrix`（不调用 `source:SetupBones()`），并手动绘制同一个
   FpbHands。这样普通的 DrawWorld 路径不变，GCAL 动画帧则在同帧取得最终姿势，不需要延后一帧，
   也不隐藏或重建血液模组引用的 FpbHands 实体。

   这个 GCAL 路径只在当前武器确认走过 `PostDrawPlayerHands` 时启用；其他武器仍走原来的自动绘制。
   它依赖 GCAL 当前实现的 `GCAL.ActiveTracks` 活动状态，以及原生 hands 的
   `PostDrawPlayerHands` 绘制路径。原版 VManip Base 没有 `GCAL.ActiveTracks`，尚未接入，详见
   [known-issues.md](known-issues.md)。若其他模组在本项目的 `PostDrawPlayerHands` 回调之后才
   修改源 hands，仍可能取到较早的姿势；当前兼容范围不包含这种同事件后置写入者。

3. **辅助视图中的视觉副本**

   `FpbViewState` 保存主视图最终 `GM:CalcView` pose，是辅助视图判断的 SSOT。当前渲染上下文的
   `EyePos()`／`EyeAngles()` 与它不同时，`FpbBody`／`FpbHands` 的 `RenderOverride` 不绘制第一人称
   视觉副本，由 RT／镜子里正常绘制的本地 Player 世界模型接管。位置差阈值来自
   `fpb_aux_view_cull_distance`（默认 32 units；0 表示任何位置差都剔除），任一角度分量差超过
   0.01° 也按辅助视图处理；`ShouldDrawLocalPlayer()` 为真时同样跳过。这样不需要按具体 RT 模组名特判。

   仍需注意：`FpbRepresentation:SyncBody`／`SyncHands` 仍在 `RenderScene` 中更新 transform，而
   `RenderScene` 可能因额外视图被多次调用；上面的剔除只解决 FpbBody／FpbHands 的辅助视图绘制，
   并不保证主视图 transform 快照绝对不被额外 `render.RenderView` 影响。后续若遇到该问题，应再加
   主视图守卫，不能让辅助 `CalcView` 写入 `FpbViewState` 或覆盖主视图的同步状态。

4. **Think 与 CreateMove 不保证同一 tick 内只调用一次**

   `Think` / `CreateMove` 的调用次数由客户端帧循环决定。`FpbBody:Ensure` 与 `FpbHands:Ensure` 都是幂等检查；CreateMove 会更新角度状态，不依赖 CreateMove 在 Think 之后立即执行。当前实现没有在 CreateMove 中创建/销毁实体。

5. **可选的 aim angle 一阶平滑**

   `fpb_aim_smoothing_tau` 默认 `0.1`；设为 `0` 时 `FpbAimCompensation` 直接把由命中点解算出的
   `aimAngles` 写入 cmd，保持精确补偿。设为正数（范围 `0`–`0.25` 秒）时，只对写入 cmd
   的 aim angles 做 `alpha = 1 - exp(-dt / tau)` 的一阶低通（用 `LerpAngle(alpha, smoothed, target)`
   插值），`_cameraAngles` 仍由 raw cmd 与 `_lastAimAngles` 的差分更新，`_smoothedAimAngles`
   单独保存输出状态。

   必须把实际写入 cmd 的平滑结果记为下一 tick 的 `_lastAimAngles`。如果仍记录未平滑的目标角，
   下一 tick 的 raw 差分就会把平滑剩余误差当成鼠标增量并累加进 `_cameraAngles`。该选项能让
   NPC 轮廓处的 aim 跳变和 ARC9 viewmodel 摇摆变缓，但快速甩枪时真实射击方向会滞后于屏幕中心；
   它不是只影响枪模的视觉平滑。

### 4.3 ARC9 与 Tool Gun viewmodel FOV

ARC9 不读取 `viewmodel_fov` cvar，而是自己实现 `SWEP:GetViewModelFOV()`。因此仅同步 cvar 时，世界渲染的 `FpbHands` 与 ARC9 原生 viewmodel pass 会使用不同 FOV，画面上表现为稳定偏移。

`FpbFovSync:SyncActiveWeapon` 对当前 ARC9 武器保存并临时包装 `GetViewModelFOV()`，让它返回当前帧 `FpbViewState:GetFov()`（最终 CalcView 的主视图 FOV；腰射时等于 `fov_desired`，ADS 时跟随缩放）。切换武器或 Shutdown 时恢复原函数。

Tool Gun（`gmod_tool`）自身和 tool stool 都没有 viewmodel FOV 设置，它继承 `weapon_base` 的
`SWEP.ViewModelFOV = 62`，因此同样不跟随 `viewmodel_fov` cvar。当前武器为 `gmod_tool` 时，
`FpbFovSync:SyncActiveWeapon` 保存并每轮写入 `weapon.ViewModelFOV = viewState:GetFov()`，切换武器
或 Shutdown 时恢复原值。`lamp_fov` 是灯光 FOV，duplicator 的 `FOV` 是图标相机 FOV，均不参与
viewmodel FOV 同步。

调试 convar（默认 0，不存档）：

- `fpb_debug_native_camera_origin`：设为 `1` 时让 `FpbCameraOrigin` 以原生 `ply:EyePos()` 为基点，
  仍继续应用 `fpb_eye_origin_forward_offset`；设为 `0` 时仍使用 eyes 附件基点。用于隔离横向相机偏移，
  也可配合前向 offset 试验与视线共轴的相机位置。
- `fpb_debug_viewmodel_state`：每秒输出主视图/viewmodel FOV 以及 `FpbViewState` 与引擎 eye 参数的差值

调试命令（只读，不改变行为）：

- `fpb_debug_bounds`：下一次 `RenderScene` 打印相机 origin/angles、Player 的 `GetHull()`（含
  世界空间位置与蹲姿 hull）、碰撞/模型/渲染包围盒、`WorldSpaceAABB`，以及 `FpbBody` 的实体
  变换和对应包围盒；字段说明见
  [相机贴墙包围盒探针](experiments/2026-12-24-camera-wall-bounds-probe.md)。

### 4.4 Body 视角角速度监控

`FpbBody:SetTransform(origin, angles)` 每个主渲染帧从传入的最终 `angles` 采样一次，计算
与上一帧的角度差并按 `RealTime()` 的时间差换算为度/秒：

- `yaw`、`pitch`、`roll` 各自角速度
- 相机 forward 的方向角速度（`dirVel`）
- 同时保留 `dirVel * 0.015`，用于对照“度/15ms”的数值

监控结果保存在 `FpbBody` 的内部字段中，供后续补偿逻辑使用；目前不修改视角或 Body 姿势。
调试 convar `fpb_debug_body_angular_velocity`（默认 0，不存档）开启后，每帧输出一条：

```text
[FPB][angvel] frame=... dt=...ms dirDelta=... dirVel=... deg/s (... deg/15ms) yawVel=... pitchVel=... rollVel=... deg/s
```

同一渲染帧内重复的 `RenderScene` 调用只采样一次，避免额外视图造成 0ms 时间差。

该 debug 输出是逐帧 `print`，本身有不可忽略的开销；评估穿模/性能时应关闭它再测试。

### 4.5 Body 状态抑制

`App:IsFirstPersonActive(ply)` 是 Body/Hands/相机/瞄准共用的状态入口。以下任一条件成立时返回
`false`：

- 玩家无效或 `not ply:Alive()`
- `ply:ShouldDrawLocalPlayer()` 为真（第三人称）
- `ply:GetObserverMode()` 非 0（观察者）
- `ply:GetRagdollEntity()` 仍是有效实体（布娃娃状态）

抑制期间：

- active 变为 suppressed 前发出 `FirstPersonBody.FirstPersonActiveChanged(player, change)`：
  `previousBody` / `previousHands` 在 callback 内仍有效，callback 返回后才 Clear；状态恢复为
  active 时先创建新 Body/Hands 再发出 `active = true` 的事件
- `Think` 中 `EnsureBody` / `EnsureHands` 清除对应 clientside prop
- `RenderScene` 的 `SyncBody` / `SyncHands` 在先一步渲染中立即 `SetNoDraw(true)`，防止状态切换的
  那一帧仍然绘制
- `CalcView` 与 `CalcViewModelView` 返回 `nil`，交回其他/默认视图链
- `CreateMove` 重置 AimCompensation，并恢复被 `FpbFovSync` 包装的 ARC9 `GetViewModelFOV()`
- `IsHandBoneMappable` 返回 `false`，因为 `FpbHands` 不再 active
- `IsHandBoneMappableStatic` / `IsBodyBoneHiddenStatic` 不受抑制状态影响，使用已缓存的模型对 mapping

### 4.6 载具手骨模式

载具判断使用 `Player:InVehicle()`（参考 MOD 的 `_InVehicle` 同源方法）。第一人称 active
且处于载具时：

- `FpbRepresentation:EnsureHands` 调用 `FpbHands:Clear()`，`SyncHands` 也会对残留 hands prop 设置 `NoDraw`
- `FpbBody:SetHideHandBones(false)`：把手骨 scale 从 NaN 恢复为 `(1,1,1)`，不清空 Body；
  同步索引列表重新包含全部骨骼，Body 复制的 player 手臂因此可见
- `IsFirstPersonActive` 仍为 `true`（Body/相机仍工作），只是不使用 FpbHands
- `FirstPersonBody:IsHandBoneMappable` 返回 `false`，外部血液/命中 remap 应使用 `GetBody()`
- 隐藏状态实际切换时发出 `FirstPersonBody.HandBoneVisibilityChanged(player, change)`；
  进入载具时 `previousHands` 在 callback 内仍有效，callback 返回后才 `Clear()`；离开载具时
  不触发该事件，而是先发出 `FirstPersonActiveChanged(active=false)` 并由旧 Body/Hands 迁移到 Player
- Hands provider 不可用（源 Hands 无效、映射校验失败或 `FpbHands` 无法创建）时同样按
  `hidden = false` 处理：清空 `FpbHands`，Body 显示全部手臂，不隐藏任何手骨
- 没有有效 active weapon 时也视为 provider 不可用：GMod 返回的 `gmod_hands` 仍有效，但位置与
  姿势不再更新；FPB 不把它当作源，改为显示 Body 手臂，并在事件回调结束后清理旧 FpbHands。

离开载具时 `FpbRepresentation` 先发 `FirstPersonActiveChanged(active=false)`、清理旧 Body/Hands，
并通过 `_rebuildPending` 把重建推迟到下一帧（`FrameNumber()` 增大后）。当前帧的
`IsFirstPersonActive` 返回 `false`，相机/瞄准/FOV 同步停止；下一帧按正常 activation 路径重新创建
Hands、设 `SetHideHandBones(true)` 并重建 Body，再发 `FirstPersonActiveChanged(active=true)`。
这样 Hands 创建期间的空档显示原生第一人称，而不是四条手臂同时可见。进入载具的模式切换仍只更新
scale/索引，不重建 Body。会被隐藏的 Body 子树是 Hands 两条 arm branch 最深公共同名 boundary 的
Body 完整子树闭包；`BodyExclusive` 随子树隐藏但不属于 mappable。

## 5. 一句话总结

`Fpb` 前缀表示“这是本项目定义的概念”；`FpbCameraOrigin`、`FpbViewState`、`FpbAimCompensation` 共同组成相机相关的显式数据层。相机原点/角度与射击原点/角度之间的差异是刻意设计；同一概念在多个模块中使用不同来源才是需要消除的问题。
