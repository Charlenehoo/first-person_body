# 已知问题

日期：2026-12-24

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
