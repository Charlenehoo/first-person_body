# Phase 1：创建 Body 与骨骼姿势同步

日期：2026-12-22

> **历史文档**：这是 Phase 1 当时的基线快照。文中的“暂不实现”“已知预期现象”以及
> “第一人称不处理状态抑制/手部/viewmodel 兼容/阴影”等描述已不代表当前 `main`。
> 已将状态抑制、`FpbHands`、viewmodel 链、手骨拓扑 API 和 Player 自身阴影纳入后续实现。
> 当前行为请以 [current-implementation.md](current-implementation.md) 和 [README.md](../README.md) 为准。

本阶段是对参考 First Person Body（workshop 3104967124）的最小重写，**不复刻它的全部行为**。

## 范围决定

- 使用全新接口，不沿用参考 FPB 的 `ply.Body`、`cl_gm_body*` CVar 与 `cl_body.*` hook。
- 第一阶段只实现创建 clientside Body，以及把玩家骨骼姿势同步到 Body。
- 模块按职责拆分，`lua/autorun/client/` 只保留启动入口。
- 仅在 LocalPlayer 模型变化时重建 Body。
- 测试时停用原 First Person Body，新插件作为替代品。
- 当前实现假设：Body 与 Player 始终同模型，同一骨骼索引就是同一骨骼，直接按索引复制，不做骨名映射与缓存。

## 关键逻辑与非关键逻辑

### 本阶段实现（关键逻辑）

- 为 LocalPlayer 创建一个与玩家当前模型相同的 clientside prop。
- 关闭 IK、物理与阴影，设置为玩家的子实体。
- 调用一次 `SetupBones()` 让 clientside prop 的骨骼数量可用，再挂载 `BuildBonePositions` 回调。
- 在 `BuildBonePositions` 中：
  - 调用 `ply:SetupBones()` 刷新玩家骨骼矩阵；
  - 因为 Body 与 Player 同模型，直接按相同骨骼索引把玩家骨骼的平移与角度复制到 Body；
  - 通过 `SetBoneMatrix` 写回 Body。
- 模型变化时销毁旧 Body 并重新创建。
- 在 `RenderScene` 中更新 Body 实体位置和朝向。
- 用移动相机代替移动头：`CalcView` 把相机原点设到玩家的 `eyes` 附件，避免头遮挡相机与穿模。
- 恢复 Facepunch base `GM:CalcView` 的视图调用链，包括载具、`drive`、玩家类和 `WEAPON:CalcView`。
- 恢复 Facepunch base `GM:CalcViewModelView` 的 viewmodel 调用链，包括 `WEAPON:GetViewModelPosition` 与 `WEAPON:CalcViewModelView`。

### 暂不实现（非关键逻辑）

- `Body_Shadow_1..4`、阴影与 `cl_drawownshadow` 兼容。
- `Body_NoDraw` 的 idle 姿势混合与蹲跳平滑。
- 头、颈、hair 的 park（它们保持可见）。
- 手部兼容与 viewmodel 武器列表。
- 自定义 `RenderOverride`、裁剪平面、SSAO 深度等渲染细节。
- 载具、VR、观察者、布娃娃、俯卧、死亡等状态抑制。
- 第三方 addon 兼容。
- UI、本地化、提示、Spell/Menu、微优化缓存。

## 模块结构

```text
lua/
  autorun/client/
    first-person_body.lua          -- 唯一的启动入口，只负责加载模块与注册 hook
  first_person_body/client/
    config.lua                     -- App 组合配置；拆分为 BodyConfig / CameraConfig
    body/
      body.lua                     -- Body 创建、查找、更新变换、模型变化重建、清理与自身骨骼同步
    camera/
      eye_origin.lua               -- eyes 附件位置查询与按模型缓存
      calc_view.lua                -- CalcView：移动相机 + Facepunch 视图调用链
      view_model_view.lua          -- CalcViewModelView：移动 viewmodel + Facepunch 调用链
```

各模块通过 `include` 返回一个 class 表，实例由 metatable + `__index` 实现：

- `FirstPersonBodyConfig.new()` → `FirstPersonBodyConfig`
- `Body.new(config.Body)` → `Body`
- `EyeOrigin.new(config.Camera)` → `EyeOrigin`
- `CalcView.new(eyeOrigin)` → `CalcView`
- `ViewModelView.new(eyeOrigin)` → `ViewModelView`

启动入口用 `FirstPersonBody.new()` 创建应用实例并注入依赖。全局只暴露这个 `FirstPersonBody` 实例。

### 子模块边界

- `body/` 只负责 Body 的增删改查与骨架同步，不引用 Camera、CalcView 或 RenderScene。
  - `Body:Ensure` / `Body:Get` / `Body:Clear` 负责实体生命周期。
  - `Body` 自己持有 `BuildBonePositions` 回调，并按相同骨骼索引同步姿势。
  - `Body:SetTransform(origin, yaw)` 只接受外部传入的变换，不关心它来自哪里。
- `camera/` 只负责 `CalcView` / `CalcViewModelView` 与眼睛附件原点查询，不引用 Body。
- 启动入口的 `FirstPersonBody` 类是唯一的组合层：
  - 它在 `Think` 中调用 `Body:Ensure`。
  - 它在 `RenderScene` 中把场景原点与 yaw 交给 `Body:SetTransform`。
  - 它把 `CalcView` / `CalcViewModelView` 的返回值交回引擎。

## 新接口

### 全局表

- `FirstPersonBody:GetBody()`：当前有效的 Body 实体，没有则返回 `nil`。
- `FirstPersonBody:ClearBody()`：销毁当前 Body；下一帧 `Think` 会按需重建。
- `FirstPersonBody:Shutdown()`：移除本插件的 hooks 并销毁 Body。
- `FirstPersonBody.Config`：`FirstPersonBodyConfig` 实例，运行时可改的第一阶段参数。

### Config

| 字段 | 默认值 | 说明 |
|---|---:|---|
| `Enabled` | `true` | 是否启用 Body 创建、骨骼同步与相机/viewmodel 调整；关闭时相关 hooks 返回 `nil`，交回默认实现 |
| `Body.RenderBoundsMin` | `Vector(-1024, -1024, -1024)` | 防剔除的渲染包围盒 |
| `Body.RenderBoundsMax` | `Vector(1024, 1024, 1024)` | 防剔除的渲染包围盒 |
| `Camera.EyeAttachment` | `"eyes"` | 用于替换相机原点的玩家附件名 |

### Hook ID

- `FirstPersonBody.EnsureBody`（`Think`）：检查 LocalPlayer 与模型，按需创建/重建 Body。
- `FirstPersonBody.SyncBody`（`RenderScene`）：组合层把场景原点与 yaw 交给 `Body:SetTransform`。
- `FirstPersonBody.CalcView`（`CalcView`）：以 eyes 附件位置为相机原点，并执行 Facepunch 视图链。
- `FirstPersonBody.CalcViewModelView`（`CalcViewModelView`）：以同一次相机偏移修正 viewmodel 位置，并执行 Facepunch viewmodel 链。

## 与参考实现的关键差异

1. 不写 `ply.Body`，也不创建 `Body_NoDraw` / `Body_Shadow_*`。
2. 不因动画序列变化重建，仅模型变化时重建。
3. Body 上的手臂/手骨早期通过 NaN bone scale 隐藏；当前实现与头部一样改为每帧复制
   Player 姿势后 park 到相机后方，见 [当前实现](current-implementation.md)。不 park
   原生 Player，也不做 `Body_NoDraw` 姿势混合；头部遮挡问题改为通过移动相机到 `eyes`
   附件解决。
4. 不提供 CVar 和设置菜单；参数通过 `FirstPersonBody.Config` 调整。
5. 不处理第三人称、死亡、载具等情况；这些抑制逻辑属于后续阶段。
6. `CalcView` 返回的相机原点不再是原始 `EyePos`，而是 `eyes` 附件位置；射击射线与视觉原点的一致性不在本模块范围。
7. 不再使用参考实现的骨骼偏移与 Body 实体偏移；避免穿模改由移动相机承担，Body 骨骼直接复制玩家骨骼，Body 实体原点直接使用相机原点。

## 游戏内验证

先停用原 First Person Body，只启用本插件，然后进入单人或本地服务器：

1. 进入地图后应看到一个与玩家同模型的 clientside prop，并跟随玩家动作。
2. 控制台执行 `lua_run print(IsValid(FirstPersonBody:GetBody()))`，应返回 `true`。
3. 查看 `lua_run print(FirstPersonBody:GetBody():GetModel())`，应与当前玩家模型一致。
4. 控制台执行 `lua_run FirstPersonBody:ClearBody()`，下一帧 Body 应自动重建。
5. 切换玩家模型，旧 Body 应被移除，新 Body 应使用新模型。
6. 调整 `FirstPersonBody.Config.Enabled` 后，下一帧应体现修改。
7. 使用带自定义 `WEAPON:CalcView` 的武器时，视图应同时保留武器调整与 eyes 附件相机修正。

以下是 Phase 1 当时按设计不处理的已知现象（历史状态；其中状态抑制、手部/viewmodel 兼容和
Player 自身阴影已在后续阶段实现）：

- 第一人称不穿模依赖移动相机到 `eyes` 附件；`CalcView` 的 origin 与原始 `EyePos` 不一致，射击射线需要后续单独对齐。
- 第三人称、死亡、载具中 Body 仍可能被绘制，因为还没有状态抑制逻辑。
- 没有 Body 阴影，也没有手部/viewmodel 兼容。

这些都属于后续阶段，不应在 Phase 1 中当作回归问题修复。
