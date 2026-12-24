# 相机贴墙/穿墙：包围盒诊断探针

日期：2026-12-24

目的：玩家靠近墙壁时相机可能已经进入墙面，而移动碰撞体仍被挡在墙外。本探针只打印
Player / FpbBody 的碰撞体、模型包围盒与相机参数，用来判断后续应该采用哪一种技术方案；
**不改变碰撞、相机、FOV 或 Body 行为**。

## 使用方式

```text
fpb_debug_bounds
```

命令会排队，并在下一次主视图 `RenderScene` 中打印一次快照，确保读取的是当前帧的 view
origin/angles 和已经同步过的 `FpbBody` 变换。

## 输出字段

### 相机

- `camera origin` / `angles`：`RenderScene` 收到的最终视图参数

### Player

- `player model / pos / angles / ducked / inVehicle / eyePos / eyeAngles`
- `playerHull`：`Player:GetHull()`，移动物理/`util.TraceHull` 使用的当前 hull（局部空间）
- `playerHullWorld`：`player pos + GetHull()`，用于直接和世界中的墙面对比
- `playerHullDuck`：`Player:GetHullDuck()`，蹲姿 hull（局部空间）
- `playerCollision`：`Entity:GetCollisionBounds()`（局部空间）
- `playerOBB`：`Entity:OBBMins()` / `OBBMaxs()`（局部空间）
- `playerModel` / `playerModelWorld`：`Entity:GetModelBounds()` 的局部包围盒，以及把该局部
  AABB 的 8 个角经 `Entity:LocalToWorld` 变换后的世界空间 AABB。Player 是实际玩家模型
  位置，可作为“可见玩家身体”的模型包围盒近似。
- `playerRender`：`Entity:GetRenderBounds()`（渲染剔除边界，不等于碰撞体）
- `playerWorldSpaceAABB`：`Entity:WorldSpaceAABB()`，基于碰撞边界的世界空间 AABB

### FpbBody

- `body model / pos / angles / parent / parentIsPlayer`
- `bodyCollision` / `bodyOBB` / `bodyModel` / `bodyModelWorld` / `bodyRender` /
  `bodyWorldSpaceAABB`：含义同 Player 部分

解释注意：

- `FpbBody` 的实体变换由 `FpbBody:SetTransform` 设置为相机 origin / 视图 yaw；它的可见骨骼
  则通过 `BuildBonePositions` 直接复制 Player 骨骼。因此 `bodyModelWorld` 是用 **FpbBody
  实体变换** 计算出的世界 AABB，并不等于实际可见骨骼网格的位置；实际可见身体的模型包围盒
  应优先看 `playerModelWorld`。
- `bodyRender` 是 FPB 为了避免剔除而设置的宽松渲染边界（约 ±1024），不是碰撞体或可见身体
  的尺寸。
