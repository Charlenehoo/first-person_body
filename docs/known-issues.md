# 已知问题

日期：2026-12-26

## 原版 VManip Base 尚未接入 FpbHands 的延后刷新

状态：**暂不兼容**（目前只处理 GCAL 活动轨道）。

GCAL 原生动画，以及通过 GCAL 的 `VManip` 兼容 API 播放的旧动画，都登记在
`GCAL.ActiveTracks`，已经能触发 FpbHands 在 `PostDrawPlayerHands` 中从最终源 Hands
重新取姿势并绘制。但单独安装的原版 VManip Base 不使用该轨道表：它的活动状态是
`VManip.VMGesture`，并在自己的 `PostDrawViewModel` 钩子里直接改写 viewmodel 的左臂骨。

当前 `FpbHands:PrepareDraw` 只检查 `GCAL.ActiveTracks`。因此原版 VManip Base 动画期间，
FpbHands 仍走 DrawWorld 自动绘制，会保留动画开始前的旧姿势，表现为 FpbHands 与原生
hands 不同步。这个问题不影响 GCAL。

后续若要兼容原版 VManip Base，应把动画活动检测扩展为
`GCAL.ActiveTracks`（排除 `legs`）或 `VManip:IsActive()`；不能用
`VManip:IsActive()` 取代 GCAL 检查，因为 GCAL 提供的兼容方法只反映
`legacy_left_arm`，看不到 GCAL 原生轨道。`VMLegs` 只驱动腿部，不需要检测。
检测到活动后仍复用同一套延后绘制和源 hands 刷新逻辑，不需要第二套实现。

## 只有 Hands 模型变化时，Body 手骨可见性缓存不会失效

状态：**未修复**（本文只记录问题与影响，暂不改代码）。

### 触发条件

Player/Body 模型保持不变，但 `Player:GetHands():GetModel()` 发生变化，且
`FirstPersonBody._handBonesHidden` 仍为 `true`。

如果 Player/Body 模型也同时改变，`FpbBody:_Destroy()` 会清空相关缓存，通常不会触发；
因此普通更换 playermodel 的测试没有暴露这个问题。

### 影响

- `FpbBody._syncBoneIndices` 仍是按旧 Hands 模型 mapping 计算的跳过列表；
- `FpbBody._manipulatedHandBones` 仍记录旧 hiddenSet 上施加的 NaN scale；
- 新 Hands 模型对应的 `hiddenSet` 不会应用到 Body 手骨，可能继续隐藏旧骨集合或漏隐藏新骨集合，
  表现为 Body 手臂可见性与新的 Hands 模型不匹配，甚至重新出现双手。

### 原因

1. `FpbRepresentation:EnsureActiveHands` 调用 `FpbHandBoneSet:RegisterHandsEntity(source)` 后，`_handsModel`
   和对应 mapping 会更新。
2. 但 `UpdateRepresentation` 只按 `hidden` 布尔值判断是否切换；当 `previousHidden == hidden == true`
   时调用 `FpbBody:SetHideHandBones(true)`，而 `SetHideHandBones` 在 `_hideHandBones` 已经是
   `true` 时直接 early return。
3. 因此既不会执行 `_ApplyHandBoneVisibility` 重新应用 hiddenSet，也不会清空 `_syncBoneIndices`。
4. `_syncBoneIndices` 目前只有两处清空：`FpbBody:_Destroy()` 和 `SetHideHandBones` 中 hidden
   布尔值真正变化的分支。`_ApplyHandBoneVisibility` 自己不会重置它。

### 修复方向（尚未实施）

在 Hands 模型或 mapping 的 hiddenSet 变化时，主动刷新 Body 手骨可见性：恢复旧的
`_manipulatedHandBones` 缩放，清空 `_syncBoneIndices`，再按当前 mapping 重新应用。也就是让缓存
失效由“hiddenSet 变化”驱动，而不是只监听 hidden 布尔值变化。
