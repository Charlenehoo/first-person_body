# 第一人称实现决策与取舍

日期：2026-12-26

本文承接 [project-positioning.md](project-positioning.md)，记录 FPB 在第一人称身体、相机与射击原点不等时的具体决策，以及参考实现的对照。它们不是通用 FPB 的规范，而是当前个人项目的设计选择。

## 参考实现的第一人称取舍

| 实现                   | Body 与 Player 的关系                                                                                                   | camPos / shootPos 的关系                                                                                                                           | 避免穿模或错位的主要方法                                                                                |
| ---------------------- | ----------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------- |
| Source / GMod 原生     | 不显示第一人称身体，没有独立 Body                                                                                       | 基本一致                                                                                                                                           | 放弃显示身体                                                                                            |
| 参考 First Person Body | 不严格重合：独立 Body，会移动 Body／偏移方式避免头身遮挡                                                                | 基本保持原生射击语义                                                                                                                               | 移动 Body、调整相机与姿态特判、park／NoDraw、阴影副本等                                                 |
| Full Body First Person | 重合：直接通过 `ShouldDrawLocalPlayer` 绘制 Player 本身                                                                 | 不一致：相机放到 Head1 附近（+Up 约 5 units），shootPos 仍原生                                                                                     | 缩小 Head1 子树隐藏头、移动相机、`fp_nearz`、用相机 trace 命中点解算 aim 并写回 cmd                     |
| Real Body              | 不严格重合：legs／arms／shadow 是独立的 `ClientsideModel` 副本；默认 `cl_back=14`、`cl_cut=16`，并有独立 pose／IK／偏移 | 不一致：`GetShootPos` 保持原生，但通过 `shootOff` 网络同步和 `EntityFireBullets` 改写有效子弹的 Src／Dir，把开火对齐到相机（最多 40 units、不穿墙） | 多副本分段绘制、custom clip plane、自动相机偏移搜索、IK／自定义姿态、改写 bullet source                  |
| 本项目                 | 严格重合：Body 与 Player 同模型、同位置、按相同骨骼索引复制姿势；Hands 只承担手部视觉                                   | 刻意不一致：camOrigin 默认是 eyes 附件加 forward offset，可用 debug 开关改用 EyePos 基点；shootPos = 原生 `ply:EyePos()`                           | raw 视角预处理 → 相机 origin trace 到准星命中点 → 以真实 `ply:EyePos()` 解算 aim 并写 cmd；不改写子弹源；可选 aim smoothing |

## 第一人称仿真原则

本项目**明确不采用 Real Body 的修改子弹源／修改 shootPos 的方法**。当前优先级如下：

1. 第一人称视觉从眼睛出发：`camOrigin` 默认位于 `eyes` 附件（可加可选 forward offset）；`fpb_debug_native_camera_origin` 用于比较 `EyePos()` 基点，或试用与视线共轴的前向相机偏移。
2. 子弹从玩家真实的射击位置 `ply:EyePos()` 出去：不修改子弹的 `Src`、`Dir` 或 `shootPos` 来迁就相机；接受“眼睛能看见，但枪线被真实近处几何挡住”的情况。
3. 身体就在身体处：Body 与 Player 同模型、同位置、同姿势重合；不为避穿模整体后移 Body 或拆成多个渲染副本（手部由 FpbHands 单独提供视觉是既有设计）。
4. 世界、viewmodel、武器框架（含 ARC9）的 FOV 必须统一。
5. 载具中通过 raw yaw clamp 限制转头（EC2 风格，默认 ±65°，可配置），只在 AimCompensation 之前处理 raw 输入。

## 当相机原点与射击原点不同

默认修正方式：

```text
相机 origin → 沿相机准星方向 trace 得到 hitPos
→ 用 (hitPos - ply:EyePos()):Angle() 解算 aimAngles
→ 写入 cmd 的 view angles
```

这不是移动子弹起点，也不是改写子弹方向。

`fpb_aim_smoothing_tau` 默认 `0`，保持精确补偿。正数只平滑写入 cmd 的最终 aim angles，用 `LerpAngle(alpha, smoothed, target)` 和 `alpha = 1 - exp(-dt / tau)` 做一阶低通；它会引入真实的快速转动射击滞后，因此只能是显式 opt-in 的手感选项。

## 相关文档

- 项目为什么从一个 First Person Body 实现调整为个人第一人称体验垂直切片：[project-positioning.md](project-positioning.md)
- 参考实现、引擎源码、兼容目标与 movement 候选路径：[references.md](references.md)
- 当前代码行为：[current-implementation.md](current-implementation.md)
- 数据与帧时序：[naming-and-frame-timing.md](naming-and-frame-timing.md)
