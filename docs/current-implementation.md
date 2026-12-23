# First Person Body 当前实现要点

日期：2026-12-23

当前 `main` 上的实现已经通过 Garry's Mod runtime 验证。详细设计与取舍见
[phase-1-body-and-pose.md](phase-1-body-and-pose.md)。

## MVP 结论

- **用移动相机代替移动头**：不 park 头、颈、hair、手臂，也不做 `Body_NoDraw` 姿势混合。
  `CalcView` 直接把相机原点设置到玩家的 `eyes` 附件，解决头遮挡相机和穿模问题。
- **不使用骨骼偏移或 Body 实体偏移**：参考实现里的 `ForwardDistance`、`ViewForwardOffset`、
  `ViewUpOffset` 等配置已经删除；Body 骨骼直接复制玩家骨骼，Body 实体原点直接使用相机原点。
- **`CalcView` 原点与原始 `EyePos` 不同**：射击射线的对齐由调用方自行处理，不在本模块范围内。

## 模块结构

```text
lua/
  autorun/client/
    first-person_body.lua          -- 组合层：加载模块、注册 hook、协调 Body 与 Camera
  first_person_body/client/
    config.lua                     -- 共享配置：Enabled / BodyConfig / CameraConfig
    body/
      body.lua                     -- Body 的增删改查、模型重建、变换与自身骨骼同步
    camera/
      eye_origin.lua               -- eyes 附件位置查询与按模型缓存
      calc_view.lua                -- CalcView：移动相机 + Facepunch 视图调用链
      view_model_view.lua          -- CalcViewModelView：viewmodel 位置修正 + Facepunch 调用链
```

### 边界

- `body/` 不引用 Camera、CalcView 或 RenderScene。
- `camera/` 不引用 Body。
- `first-person_body.lua` 里的 `FirstPersonBody` 是唯一的组合层：
  - `Think` → `Body:Ensure`
  - `RenderScene` → `Body:SetTransform`
  - `CalcView` / `CalcViewModelView` → Camera 返回结果交回引擎

## Body

- 为 LocalPlayer 创建与玩家同模型的 clientside prop，设置 `SetParent(ply)`。
- 关闭 IK、物理、阴影，并设置宽松的 `RenderBounds` 防止剔除。
- 仅在 LocalPlayer 模型变化时销毁并重建。
- Body 自己持有 `BuildBonePositions` 回调；回调 ID 保存在 Body 实例的 `_callbackId`，
  不向 `Entity` 注入自定义字段。
- **同模型、同骨骼索引直接同步**：假设 Body 与 Player 同模型时，同一索引就是同一骨骼，
  因此直接按相同索引复制骨骼矩阵；不再有 `Bones` 模块、骨名映射或缓存。
- 公开方法：`Body.new(config.Body)`、`Ensure`、`Get`、`Clear`、`SetTransform(origin, yaw)`。

## Camera

### CalcView

1. 构造 `CamData`：`origin/angles/fov/znear/zfar` 与 `drawviewer = false`。
2. 用 `EyeOrigin:Get(ply)` 找到 `eyes` 附件位置，替换 `view.origin`。
3. 按 Facepunch base `GM:CalcView` 的顺序继续调用：
   - 载具：`CalcVehicleView`
   - `drive.CalcView`
   - `player_manager.RunClass(ply, "CalcView", view)`
   - `WEAPON:CalcView(ply, Vector(origin), Angle(angles), fov)`
4. 武器回调的返回值按 `newOrigin or view.origin`、`newAngles or view.angles`、
   `newFov or view.fov` 合并。

### CalcViewModelView

- 必须保留 `CalcViewModelView` 的接线。
- 使用与 `CalcView` 相同的 `eyes` 附件位置修正 viewmodel 位置，并对 `oldEyePos` 应用相同 delta。
- 恢复 Facepunch base `GM:CalcViewModelView` 调用链：
  - `WEAPON:GetViewModelPosition`
  - `WEAPON:CalcViewModelView`

### 失败实验

- **实验**：取消 `FirstPersonBody.CalcViewModelView` 的接线，只保留 `CalcView`。
- **结果**：武器位置不正确，实验未通过。
- **结论**：`view_model_view.lua` 及其 hook 接线必须保留；实验分支已删除。

## 配置

- top-level：`FirstPersonBody.Config.Enabled`
- body：`FirstPersonBody.Config.Body.RenderBoundsMin` / `RenderBoundsMax`
- camera：`FirstPersonBody.Config.Camera.EyeAttachment`，默认 `"eyes"`

## Hook ID

- `FirstPersonBody.EnsureBody`（`Think`）
- `FirstPersonBody.SyncBody`（`RenderScene`）
- `FirstPersonBody.CalcView`（`CalcView`）
- `FirstPersonBody.CalcViewModelView`（`CalcViewModelView`）

## 公开 API

```lua
FirstPersonBody:GetBody()
FirstPersonBody:ClearBody()
FirstPersonBody:Shutdown()
FirstPersonBody.Config
```

## 暂不实现

- 阴影、`Body_NoDraw` 混合、头/手 park、手部兼容。
- 自定义 `RenderOverride`、裁剪平面、SSAO 深度等渲染细节。
- 载具、VR、观察者、布娃娃、死亡等状态抑制。
- 第三方 addon 兼容、UI、本地化与性能微优化。
