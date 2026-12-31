# First Person Body 当前实现要点

日期：2026-12-26

当前 `main` 上的实现已经通过 Garry's Mod runtime 验证。详细设计与取舍见
[phase-1-body-and-pose.md](phase-1-body-and-pose.md)。

## MVP 结论

- **移动相机 + 隐藏 Body 头部和手臂**：正常第一人称模式下 Body 上的手臂/手骨与固定
  `ValveBiped.Bip01_Neck1` 头部子树都 park 到相机后方；驾车时手臂恢复显示（见下）。
  `CalcView` 把相机原点设置到玩家的 `eyes` 附件并叠加前向 offset。每次
  `BuildBonePositions` 先复制 Player 当前姿势，再通过 `SetBoneMatrix` 把隐藏集合的骨骼
  translation 写为同一个相机后方点（沿当前视线向后 32 units），旋转仍跟随 Player。
  这避免了 NaN 的原点碎片，也避免零缩放后纯隐藏骨三角形仍残留在镜头前方。辅助视图剔除
  会让 Body 在镜子／RT 中整体不绘制，由 Player 世界模型接管。
  该隐藏只作用于客户端 Body，不修改 Player 骨骼、Attachment 或命中判定，也不做
  `Body_NoDraw` 姿势混合。
  前向 offset 默认已改为 `0`；需要时可通过 `fpb_eye_origin_forward_offset` 恢复，或使用
  `fpb_camera_znear` 调整 CalcView 的近裁剪距离来处理近距离穿模。
  手臂/手骨边界由 `body/fpb_hand_bones.lua` 从 Hands/Body 两棵真实骨架拓扑推导，不再使用
  参考 MOD 遗留的静态根骨名单；隐藏/显示与 mappable API 共用同一份 mapping。
- **不使用骨骼偏移或 Body 实体偏移**：参考实现里的 `ForwardDistance`、`ViewForwardOffset`、
  `ViewUpOffset` 等配置已经删除；可见 Body 骨骼直接复制玩家骨骼，Body 实体原点直接使用
  相机原点。
- **Body 阴影使用 Player 自身**：Body 与 Player 完全重合，因此不创建 `Body_Shadow_*` 克隆。
  `FpbBody` 与 `FpbHands` 的 `RenderOverride` 都会跳过 `STUDIO_SHADOWDEPTHTEXTURE` 绘制，
  避免视觉副本在 flashlight／projected texture 的 shadow depth pass 中重复投出玩家影子；其他
  pass 仍正常 `DrawModel(flags)`。第一人称 active 且 `fpb_body_shadow` 为 true 时，FPB 临时把
  `cl_drawownshadow` 设为 1，让本地 Player 自己绘制阴影；离开 active 或 Shutdown 时恢复此前值。
- **辅助视图剔除**：`FpbViewState` 保存主视图最终 `GM:CalcView` pose。`FpbBody`／`FpbHands` 的
  `RenderOverride` 读取当前 `EyePos()`／`EyeAngles()` 与这份主视图状态；当本地 Player 世界模型
  被要求绘制（`ShouldDrawLocalPlayer()`），或当前渲染相机与主视图位置差超过
  `fpb_aux_view_cull_distance`，或任一角分量差超过 0.01°，便不绘制副本，避免镜子和 RT Camera
  中出现第二对手。`fpb_aux_view_cull_distance` 默认 32 units、范围 0–4096、客户端存档；设为 0
  会剔除任何不同的相机位置。
- **`CalcView` 原点与原始 `EyePos` 不同**：射击射线的对齐由调用方自行处理，不在本模块范围内。
- **基础状态抑制**：`App:IsFirstPersonActive` 在死亡、观察者、布娃娃或第三人称时关闭
  Body/Hands/相机/瞄准/FOV 同步；抑制时 Body 与 Hands 会被清理，并在同一帧的 RenderScene
  阶段先设置 `NoDraw`。
- **载具/无 Hands 模式**：`Player:InVehicle()` 为真或 Hands provider 不可用时清空
  `FpbHands`，并让 `FpbBody` 不隐藏手骨而是复制并显示 Body 手臂；Hands 恢复后按派生出的
  完整 Body 子树隐藏。没有有效 active weapon 也按 provider 不可用处理：GMod 仍会返回有效的
  `gmod_hands`，但它的位置和姿势会冻结在最后一件武器处，不能作为 FPB 的源姿势。此时
  `FirstPersonBody:IsHandBoneMappable` 返回 `false`，血液 remap 应走 Body。
- **离开载具重建**：检测到 `InVehicle()` 从 `true` 变为 `false` 且第一人称 active 时，先发出
  `FirstPersonActiveChanged(active=false)`，清理旧 Body/Hands，并把本次重建推迟到下一帧。当前
  帧的 `IsFirstPersonActive` 返回 `false`，相机/瞄准/FOV 同步也停止，因此卡顿发生在重建 Hands
  时，屏幕上保留的是原生第一人称画面，而不是 Body 手臂与 FpbHands 同时可见。下一帧按正常
  activation 流程重建 Body/Hands 并发出 `FirstPersonActiveChanged(active=true)`。
- **手骨可见性事件**：进入载具等导致手骨隐藏状态变化时发出
  `FirstPersonBody.HandBoneVisibilityChanged(player, change)`；`change.source` / `change.target`
  给出可迁移血液的实体，`previousHands` 在进入载具的 callback 内仍然有效。离开载具的
  拆除/重建改走 `FirstPersonActiveChanged`，不触发本事件。
- **第一人称 active 事件**：死亡、观察者、布娃娃、第三人称以及离开载具重建等 active → suppressed
  切换前发出 `FirstPersonBody.FirstPersonActiveChanged(player, change)`；`previousBody` /
  `previousHands` 在 callback 内仍然有效，callback 返回后才清理，`target` 为玩家。恢复 active
  时先创建新 Body/Hands 再发事件。
- **手骨与 Body 隐藏骨 API**：Hands 只保留 `IsHandBoneMappableStatic`（同名交集）与
  `IsHandBoneMappable`（当前 active 可映射）。`IsBodyBoneHidden` 返回当前 FpbBody 上实际被
  隐藏的骨集合（手骨、头骨及未来规则并集），`IsBodyBoneHiddenStatic` 返回当前 Player/Body
  模型按 hide 规则会被隐藏的集合。静态查询不受 active/载具/实体当前是否存在影响，但 Hands 部分
  依赖已注册的 Hands 模型拓扑。
- **动态 Hands 模型**：`FpbHands:Ensure` 从 `Player:GetHands():GetModel()` 取得当前模型；源 Hands
  模型变化时重建 prop，并由 `FpbHandBoneSet:RegisterHandsEntity` 注册新模型、按骨架拓扑重新推导映射。
  `EnsureActiveHands` 先用源 Hands 实体注册并验证 mapping，只有 mapping 有效才创建 FpbHands prop；
  对称性校验只比较 ValveBiped 标准动画骨。源 Hands 或 mapping 不可用时，旧 FpbHands 会保留到
  `HandBoneVisibilityChanged` 回调结束，再按事件时序清理。
- **FpbHands 绘制时机**：平时仍由 DrawWorld 自动绘制，`BuildBonePositions` 显式读取源 Hands 的当前
  姿势。检测到 GCAL 有非 `legs` 活动轨道，且当前武器最近一帧走过 `PostDrawPlayerHands` 时，
  `FpbHands:PrepareDraw` 会取消该帧的自动绘制；`PostDrawPlayerHands` 回调随后从 GCAL 已更新完成的
  源 Hands 复制完整骨骼矩阵，并手动绘制同一个 FpbHands 实体。刷新期间不调用源 Hands 的
  `SetupBones()`，避免撤销 GCAL 的覆盖；不隐藏、不删除、不重建 FpbHands。原版 VManip Base
  暂未接入这一路径，详见 [known-issues.md](known-issues.md)。
- **隐藏原生 hands**：`FpbHands` 有效且 `fpb_hide_native_hands` 开启时，在原生 `gmod_hands`
  实体上安装一个空的 `RenderOverride`，让 GMod 的 `PostDrawViewModel` 以及显式调用
  `hands:DrawModel()` 的模组都只跳过绘制。原生实体不删除、不设置 `NoDraw`，动画、骨骼姿势与
  所有 `PreDrawPlayerHands`／`PostDrawPlayerHands` hooks 仍照常执行，因此 GCAL 的动画渲染和
  延后刷新不会被短路。原始 `RenderOverride` 会被保存；FPB 停用、Hands provider 消失、切换
  源实体或关闭该 ConVar 时恢复。若其他模组在激活期间覆盖该 override，FPB 下次 `Ensure` 会
  重新安装并保存最新的原值；原生 hands 的视觉所有权由最后安装者决定。
- **骨骼复制尊重引擎可写性**：`FpbHands` 逐骨复制前检查 `BONE_USED_BY_ANYTHING`，并拒绝只有
  `BONE_USED_BY_BONE_MERGE`、不含 hitbox／attachment／任意顶点 LOD 标记的纯合并辅助骨。
  `kassar_arms.mdl` 的 `L_Wrist`／`R_Wrist` 就属于此类：`GetBoneMatrix` 能返回矩阵，但对它们
  调用 `SetBoneMatrix` 会报 “Bone is unwriteable”。它们的 `Ulna` 扭转骨仍有顶点／hitbox 标记，
  且由引擎程序化计算，仍按原逻辑复制。`FpbBody` 同样先检查 `BONE_USED_BY_ANYTHING` 再读取/写入。
- **已知问题**：同一 Body 模型下只有 Hands 模型变化且 hidden 保持 `true` 时，Body 的
  `_hiddenHandBones` 隐藏集合不会刷新，详见
  [known-issues.md](known-issues.md)。当前暂不修复。

## 模块结构

```text
lua/
  autorun/client/
    first-person_body.lua          -- 入口：include fpb_runtime.lua
  first_person_body/client/
    fpb_runtime.lua                -- 懒加载模块、App 生命周期、hook 注册、fpb_disabled 切换
    fpb_app.lua                    -- App 组合、公开查询 API、帧回调转发、_Shutdown
    fpb_representation.lua         -- active/Body/Hands 表示状态机、可见性事件、Player 阴影
    fpb_config.lua                 -- 内部配置（Body/Camera）+ 客户端 ConVar 定义表
    charlene_log.lua               -- 客户端日志库（fpb_log_level 控制输出等级）
    hands/fpb_hands.lua            -- FpbHands prop 生命周期与姿势同步
    body/
      fpb_body.lua                 -- Body 的增删改查、模型重建、变换与自身骨骼同步
      fpb_hand_bones.lua           -- 双模型手骨拓扑与 mapping
    camera/
      fpb_camera_origin.lua        -- eyes 附件位置/骨骼查询与按模型缓存
      fpb_calc_view.lua            -- CalcView：移动相机 + Facepunch 视图调用链
      fpb_view_model_view.lua      -- CalcViewModelView：viewmodel 位置修正 + Facepunch 调用链
      fpb_fov_sync.lua             -- FOV 同步（含 ARC9 与 Tool Gun 适配）
      fpb_aim_compensation.lua     -- 瞄准补偿
      fpb_raw_view_preprocessor.lua -- raw 输入 pitch/载具 yaw 约束
      fpb_view_state.lua           -- 相机状态快照
```

### 边界

- `body/` 不引用 Camera、CalcView 或 RenderScene。
- `camera/` 不引用 Body。
- `fpb_runtime.lua` 只负责启动/停止 App 并注册 hooks；它不直接操作 Body/Camera 内部。
- `fpb_app.lua` 是组合层与公开门面：持有所有模块，公开查询方法委托给各模块；
  内部 hook 方法以 `_` 开头。
- `fpb_representation.lua` 负责 `active` 推导、Body/Hands 生命周期与可见性状态机、事件和 Player 阴影。

## Body

- 为 LocalPlayer 创建与玩家同模型的 clientside prop，设置 `SetParent(ply)`。
- 关闭 IK、物理、阴影，并设置宽松的 `RenderBounds` 防止剔除。
- 仅在 LocalPlayer 模型变化时销毁并重建。
- Body 自己持有 `BuildBonePositions` 回调；回调 ID 保存在 Body 实例的 `_callbackId`，
  不向 `Entity` 注入自定义字段。
- **同模型、同骨骼索引直接同步**：假设 Body 与 Player 同模型时，同一索引就是同一骨骼，
  因此直接按相同索引复制骨骼矩阵。手臂/手骨的隐藏集合由
  [双模型手骨边界](hand-bone-ssot.md) 推导：Hands 两分支的最浅同名 boundary 在 Body 上的
  完整子树闭包（包含 BodyExclusive），并按模型对缓存。
- 骨骼同步循环保留 `body:GetBoneMatrix(i)` 作为 Body 可写骨骼矩阵和有效性检查；
  Player 侧改用 Body 实例复用的 `VMatrix` + `Entity:CopyBoneMatrix`，避免每帧为 Player
  再分配一份 `VMatrix`。Hands active 时保留 `_hiddenHandBones` 隐藏集合；隐藏的手骨与
  头部骨都在同一回调中复制 Player 当前旋转后 park 到相机后方。Hands 不 active 时清空手部
  隐藏集合，Body 手臂恢复显示。park 位置随每个 `BuildBonePositions` 周期和相机姿态重新写入。
- 公开方法：`Body.new(config.Body, handBoneSet)`、`Ensure`、`Get`、`Clear`、`SetTransform(origin, angles)`。

## Camera

### CalcView

1. 用 `EyeOrigin:Get(ply)` 找到 `eyes` 附件位置；找不到则回退到传入的 `origin`。
2. 把该位置作为 `origin` 调用当前 gamemode 的 `GM:CalcView`。
3. 直接返回 `GM:CalcView` 的结果。

因此 Facepunch base `GM:CalcView` 中的载具、`drive.CalcView`、玩家类、`WEAPON:CalcView`
调用链以及 gamemode 自己的 `GM:CalcView` 覆盖都会照常执行；本模块不再重复实现这条链。

### CalcViewModelView

- 必须保留 `CalcViewModelView` 的接线。
- 使用与 `CalcView` 相同的 `eyes` 附件位置修正 viewmodel 位置，并对 `oldEyePos` 应用相同 delta。
- 把修正后的位置传给当前 gamemode 的 `GM:CalcViewModelView`，并直接返回其结果。
- 因此 Facepunch base `GM:CalcViewModelView` 中的 `WEAPON:GetViewModelPosition`、
  `WEAPON:CalcViewModelView` 调用链以及 gamemode 自己的覆盖都会照常执行；本模块不再重复实现这条链。

### 失败实验

- **实验**：取消 `FirstPersonBody.CalcViewModelView` 的接线，只保留 `CalcView`。
- **结果**：武器位置不正确，实验未通过。
- **结论**：`view_model_view.lua` 及其 hook 接线必须保留；实验分支已删除。

## 配置

- 内部配置对象 `FpbConfig` 在 `App.new` 内创建并传给子模块，不再通过 `FirstPersonBody.Config` 对外暴露。
- body：`Body.RenderBoundsMin` / `RenderBoundsMax`
- camera：`Camera.EyeAttachment`，默认 `"eyes"`
- 启用/禁用只通过 `fpb_disabled` ConVar；已移除 `FirstPersonBody.Config.Enabled`。

客户端 ConVar：

- 所有 FPB 客户端 ConVar 的**名称、默认值、是否存档、help 文本与范围**统一定义在
  `lua/first_person_body/client/fpb_config.lua` 的 `FpbConfig.ConVars`；业务模块只通过
  `FpbConfig.GetConVar(name)` 获取/创建 ConVar，不再在模块内重复默认值或范围。下方列表是
  这些定义的对外说明，修改默认值或范围时只改 `FpbConfig.ConVars`。
- `fpb_disabled`：默认 `0`（客户端存档 + userinfo）；设为 `1` 时完全禁用本模块，runtime 立即
  移除全部 FPB 功能 hooks，调用 App 清理 Body/Hands、恢复阴影与 FOV 同步并置空全局对象；设回
  `0` 时重新创建应用并注册 hooks。userinfo 让服务器端的 hull 偏移模块也能读取禁用状态。
- `fpb_eye_origin_forward_offset`：默认 `0`，范围 `-32`–`32`；从当前相机基点沿相机 forward
  移动原点，正数向前、负数向后。`fpb_debug_native_camera_origin` 为 `0` 时基点是 eyes 附件；
  为 `1` 时基点是原生 `ply:EyePos()`，但前向 offset 仍然生效。
- `fpb_aim_smoothing_tau`：默认 `0.1`，范围 `0`–`0.25` 秒，客户端存档。`0` 保持精确补偿；
  正数对最终写入 cmd 的 aim angles 做一阶低通，`alpha = 1 - exp(-dt / tau)`，再用
  `LerpAngle(alpha, smoothed, target)` 插值。相机角仍按鼠标差分更新，`_lastAimAngles` 保存
  实际写出的平滑结果，避免残差污染相机；它只平滑 aim 输出，会让高速转动时的射击方向滞后于
  屏幕中心。该选项用于试验 ARC9 的 viewmodel 视觉稳定性。
- **CreateMove 输入来源**：当前仍使用 `cmd:GetViewAngles()` 与 `_lastAimAngles` 的差分。
  该差分也会包含其他插件写入命令的角度；对于 Tarkov Movement 等增量式瞄准抖动，两种 hook
  顺序都能保留其效果。曾试验直接用 `cmd:GetMouseX/Y` 作为输入，但会在 Tarkov 先执行时覆盖
  其最终角度写入并导致力竭抖动消失，因此已回滚。完整推导和未实施的 hook 接管备选方案见
  [CreateMove 兼容性](create-move-compatibility.md)。
- `fpb_camera_znear`：默认 `0`；`0` 沿用 CalcView 传入的原 znear，正数覆盖传给
  `gamemode:CalcView` 的 znear（范围 `0`–`64`）。
- `fpb_camera_zfar`：默认 `0`；`0` 沿用 CalcView 传入的原 zfar，正数覆盖传给
  `gamemode:CalcView` 的 zfar（范围 `0`–`65536`）。
- `fpb_body_shadow`：默认 `1`；第一人称 active 时让本地 Player 使用自身阴影，对应临时设置
  `cl_drawownshadow 1`。Body/Hands prop 本身仍禁用阴影，不创建额外 shadow entity。
- `fpb_hide_native_hands`：默认 `1`；FPB 接管手部显示时隐藏 GMod 原生 `gmod_hands` 绘制，
  但保留实体、hook 与动画姿势更新。实现方式是临时替换原生 hands 的 `RenderOverride`；设为
  `0` 可同时显示原生 hands 与 FpbHands，用于 A/B 对比。
- `fpb_vehicle_yawlock`：默认 `1`；载具内对 `CUserCmd` 的 yaw 做 EC2 风格的夹紧，中心为渲染身体
  的朝向（pod 为 0，其余为 90），不改变 pitch/roll。
- `fpb_vehicle_yawlock_max`：默认 `65`，范围 `5`–`180`；载具 yaw 相对中心的最大允许偏转角。
- `fpb_log_level`：默认 `warn`；FPB 日志打印等级，可选 `trace`、`debug`、`info`、`warn`、`error`，
  控制日志库是否输出对应级别消息。
- `fpb_hull_offset_x` / `fpb_hull_offset_y` / `fpb_hull_offset_z`：默认 `0`，范围 `-64`–`64`，
  客户端存档 + userinfo；手动给站立和蹲姿 `Player:SetHull` mins/maxs 的对应轴加偏移。
  `shared/fpb_hull_offsets.lua` 在客户端修改 `LocalPlayer`，服务器按
  `Player:GetInfoNum` 修改每个玩家的 hull；三个值都为 0 时恢复应用前的 hull 基线。
  方向是 SetHull 的玩家原点 AABB 轴，不随 view/yaw 旋转；不做墙壁 trace 等自动调整。

## Hook ID

- `FirstPersonBody.EnsureBody`（`Think`）
- `FirstPersonBody.SyncBody`（`RenderScene`）
- `FirstPersonBody.CalcView`（`CalcView`）
- `FirstPersonBody.CalcViewModelView`（`CalcViewModelView`）
- `FirstPersonBody.HullOffsets`（`Think`，双端：应用手动 hull 偏移）
- `FirstPersonBody.HandBoneVisibilityChanged`（hook.Run：Hands provider / Body 手骨隐藏状态变化）
- `FirstPersonBody.FirstPersonActiveChanged`（hook.Run：第一人称表示清理/恢复）

## 公开 API

外部 addon 的完整使用说明、事件字段和状态速览见 [对外 API](../README.md)。

```lua
FirstPersonBody:GetBody()
FirstPersonBody:GetHands()
FirstPersonBody:IsHandBoneMappable(ent, bone) -- 当前 active 且可同名映射到 Hands
FirstPersonBody:IsHandBoneMappableStatic(ent, bone) -- 静态同名可映射交集
FirstPersonBody:IsBodyBoneHidden(ent, bone) -- 当前 FpbBody 上实际被隐藏的骨集合
FirstPersonBody:IsBodyBoneHiddenStatic(ent, bone) -- 当前模型下默认会被 hide 规则的骨集合
FirstPersonBody:IsFirstPersonActive(ply)
```

`_EnsureBody`、`_EnsureHands`、`_SyncBody`、`_SyncHands`、`_CalcView`、`_CalcViewModelView`、
`_CreateMove`、`_Shutdown`、`_GetMappingInfo` 为内部方法，不属于对外 API。

## 暂不实现

- `Body_NoDraw` 混合方案（当前改为在 Body prop 上 park 头部与手臂隐藏集合，并保留辅助视图
  剔除来避免镜子／RT 中看到混合权重拉伸）。
- 通用自定义 `RenderOverride` 管线、裁剪平面、SSAO 深度等渲染细节（当前仅在 `FpbBody`／`FpbHands`
  的 `RenderOverride` 中过滤 `STUDIO_SHADOWDEPTHTEXTURE`，其余 pass 正常 `DrawModel`）。
- VR、Prone、`ShouldDisableLegs`、完整载具相机/`GetAllowWeaponsInVehicle` 特判等进一步
  状态抑制（基础死亡/观察者/布娃娃/第三人称与载具手骨模式已实现）。
- 第三方 addon 兼容、UI、本地化与性能微优化。
