# GCAL 左手动画手部兼容

联调目标：Garry's Mod Compliant Armature Layer（GCAL，Steam 3727245204）。

## 现象与原因

GCAL 播放左手动画时，会在源 Hands 上覆盖左臂骨骼矩阵，并绘制自己的动画模型。
FPB 旧实现把 FpbHands 当作普通 DrawWorld ClientProp 自动绘制，`BuildBonePositions`
又在此时显式调用 `source:SetupBones()`：

- FpbHands 的取姿势早于 GCAL 的 `PreDrawPlayerHands` 骨矩阵覆盖；
- 显式 `SetupBones()` 还会清掉源 Hands 上已经应用的 GCAL 覆盖；
- 结果源 Hands 显示动画左手，FpbHands 仍显示旧姿势，出现两只手。

GCAL 源码依据：`gcal/gcal_core.lua` 的 `RenderTracks` 在 `PreDrawPlayerHands` 回调中
对目标骨骼调用 `SetBoneMatrix`；`ApplyBones` 在需要时绘制动画模型。

## 当前实现

- FpbHands prop 始终 `SetNoDraw(true)`，卸载它的 DrawWorld 自动绘制。
- 运行时新增 `PostDrawPlayerHands` 钩子，在原生 Hands 和全部 `PreDrawPlayerHands`
  钩子执行完之后，用源 Hands 的最终骨骼矩阵手动绘制 FpbHands。
- `FpbHands:_BuildBonePositions` 直接复制源骨骼的完整 `VMatrix`（含旋转与 scale），
  不再调用 `source:SetupBones()`，因此 GCAL 的覆盖不会被撤销。
- 没有走玩家手部绘制链的武器由 `PreDrawEffects` 兜底；此时如果 GCAL 有活动轨道，
  GCAL 的 `RenderTracks` 已经刷新过源 Hands，兜底不再重建源姿势。否则仍显式调用
  `source:SetupBones()` 取得当前姿势。
- 停止 FPB（`fpb_disabled=1`）或 active 失效时，运行时/同步层会移除或关闭手动绘制。

## 运行时验证重点

1. 普通武器播放 GCAL 左手动画时只剩一只动画手，并且 FpbHands 与动画手同步。
2. 动画开始、循环、结束以及中断（换枪、死亡）时不残留旧姿势。
3. 非 GCAL 场景下普通持枪、换弹、切换武器仍显示 FpbHands，没有消失或一帧滞后。
4. 使用不触发 `PostDrawPlayerHands` 的脚本武器时走兜底路径，手部仍可见。

普通持枪时 FpbHands 与原生 Hands 重合，难以判断 FpbHands 是否实际绘制。可设置
`fpb_debug_independent_viewmodel_fov 1`，让 `viewmodel_fov` 不再跟随 `fov_desired`，
两者因投影不同而分离；测试结束后设回 0。
