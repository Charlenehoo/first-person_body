# 踩坑记录

日期：2026-12-25

本文记录 Body 头部隐藏、出载具瞬间的四臂 seam，以及 Tool Gun viewmodel FOV 的排查结论。
这些结论对应的实现已经进入 `main`。

## 1. Body 头部隐藏

### 最终实现

- 固定隐藏根为 `ValveBiped.Bip01_Neck1`，遍历其完整子树；Breen 上这棵子树是
  `Neck1`、`Head1`、`forward` 三根骨。
- 头部骨仍然留在每帧同步列表中。`BuildBonePositions` 里先复制 Player 当前骨骼矩阵的
  平移和旋转，再把该次矩阵的 scale 设为 `(0, 0, 0)`，然后 `SetBoneMatrix` 写回。
- 手部仍走原来的 NaN 路径：`ManipulateBoneScale(bone, Vector(nan, nan, nan))` 设置一次，
  隐藏的手骨从同步列表排除。
- `IsBodyBoneHidden` 查询当前手部隐藏集合与 `Neck1` 子树的并集；静态查询同样固定查找
  `Neck1`。模型没有 `Neck1` 时不会回退到猜测的骨。

### 失败方案与原因

#### 1. NaN scale 只隐藏 `Head1`

目标是 `eyes` 附件绑定的 `Head1`，对它及后代做 NaN scale。Breen 上出现世界原点附近的
碎片。[Facepunch/garrysmod-issues#7063](https://github.com/Facepunch/garrysmod-issues/issues/7063)
说明了原因：NaN 确实能让目标骨不可见，但一个顶点如果同时受隐藏骨和未隐藏骨影响，混合
权重会采样被破坏的隐藏骨变换，顶点被甩到世界原点。

`eyes` 附件本身也不是稳定的隐藏边界：它的 `Bone` 通常指向 `Head1`，但头部蒙皮的混合
权重会跨到父骨 `Neck1`。最后放弃了从附件推导隐藏根的思路，直接固定为 `Neck1`。

#### 2. 一次性 `ManipulateBoneScale(Vector(0, 0, 0))` 隐藏 `Head1` 子树

这个方案在创建 Body 后设置一次零缩放，并把头部骨从同步列表排除。它有两个问题：

1. 隐藏根只到 `Head1`，没有覆盖 `Neck1` 以及更低层的权重边界；
2. 头部骨不再复制 Player 姿势，零缩放作用在 Body 自己的动画姿势上，而不是 Player
   当前姿势。

这里有一个容易混淆的点：**`ManipulateBoneScale` 本身是持久状态，并不需要每帧设置**。
当前手部 NaN 只设置一次就能一直隐藏，就是证明。即使每帧重复调用同一组合的零缩放，
只要根仍是 `Head1` 且继续跳过 Player 姿势同步，问题仍然存在。

最终实现之所以每个 `BuildBonePositions` 都设置零缩放，是因为它每轮都要用 Player 当前
矩阵覆盖头部骨；这次 `SetBoneMatrix` 之后，缩放必须跟当前矩阵一起重新写入。也就是
“每轮复制 Player 姿势和零缩放矩阵”这一整体，而不是“zeroVector 必须每帧设置”。

#### 3. Park 到相机后方

Park 模仿了参考 First Person Body 3104967124 的普通第一人称路径：把隐藏骨矩阵的
translation 改到相机后方约 32 units。它适合检查参考 MOD 的渲染取舍，但不适合作为当前
项目的最终头部隐藏方式。

在 Breen 上，`hidden=53` 的手部 NaN 集合已经覆盖了左右 Clavicle 的完整子树，包括
`Trapezius`、`Bicep`、`Shoulder` 等参考 MOD 的 garbage 骨。因此把参考 MOD 的
`playermodelbones` 名单加入 Park 集合对 Breen 没有增加任何骨，Park 集合仍然只有
`Neck1`、`Head1`、`forward`（3 根）。

解析 Breen 的 `.mdl` 与 `.vvd` LOD0 权重可以看到：

- 69 根骨；
- 79 个顶点混合 `Spine4 + Neck1`；
- 55 个顶点混合 `Spine2 + Head1`；
- 151 个头部相关顶点与可见骨共享权重，另有 47 个还混有手臂权重。

所以纯 Park 把这些头部骨移到相机后方时，混合权重的顶点会被拉成三角面。正常第一人称
镜头里通常看不到，但在镜子或 RT Camera 中能看到；这是 Park 的几何结果，不是随机
Bug。参考 MOD 的普通路径同样不把 `Spine4` 放入 park 名单，因此仅照抄名单不能解决
Breen 的边界权重。

最终采用的零缩放矩阵不会像 Park 那样把混合顶点拉到远处，也不会出现 NaN 的原点碎片。

### 历史实验

以下旧分支的本地引用已经删除（`experiment/head-park`、`fix/head-shrink-origin`、
`reference/head-shrink`）；提交只在需要追溯旧尝试时有用：

- `f3f9554`：首次尝试用 NaN/隐藏骨 API 隐藏 `Head1` 子树。
- `e3e8c28`：把 `Head1` 子树的 NaN 改为一次性零缩放。
- `1dc7312`：回滚头部隐藏及隐藏骨 API。
- `94cefea`：只在旧分支上验证 Park，并引入了调试开关；不是最终实现。
- `1597ced`：最终合并到 `main` 的固定 `Neck1` 子树 + 每轮零缩放矩阵实现。

## 2. 出载具瞬间的四条手臂

现象是离开载具的瞬间，Body 手臂与 `FpbHands` 手臂同时可见。它早已存在，只是 CPU
不忙时中间状态只持续很短；帧卡顿时更容易被看到。

旧路径中，`UpdateRepresentation` 在载具退出时先 `EnsureActiveHands`，因此 `FpbHands`
已经创建，随后才 `SetHideHandBones(true)` 隐藏 Body 手臂。卡顿或中间渲染就落在两者同时
可见的窗口里。

最终实现把“拆除”放在“重建”之前：

1. 检测到 `InVehicle()` 从 `true` 变为 `false` 且第一人称 active，立即发出
   `FirstPersonActiveChanged(active = false)`，callback 内旧 Body/Hands 仍有效；
2. `NoDraw`、清理旧 Body/Hands，设置 `_rebuildPending` 并记录当前 `FrameNumber()`；
3. 当前帧余下时间 `IsFirstPersonActive` 返回 `false`，相机、瞄准、FOV 同步和实体
   Ensure 全部停掉；
4. 下一帧才解除 pending，走正常 activation：此时 Body 尚不存在，先创建新的 `FpbHands`，
   再创建 Body 并应用手部 NaN 隐藏，最后发出 `FirstPersonActiveChanged(active = true)`。

如果 Hands 创建或血液迁移造成卡顿，屏幕停留在上一帧原生第一人称画面，而不是四臂
中间态。无卡顿时这一帧空档很短，但这是为消除该 seam 主动接受的代价。

事件契约的变化：

- 进入载具仍触发 `HandBoneVisibilityChanged(hidden = false)`；
- 离开载具不再触发 `HandBoneVisibilityChanged(hidden = true)`，改用
  `FirstPersonActiveChanged` 的 deactivation → activation 成对事件；
- GHM PhysBlood 的 `FirstPersonActiveChanged` 监听器已经支持这条迁移路径。只监听旧
  `HandBoneVisibilityChanged` 处理离开载具的第三方 addon 需要同步调整。

## 3. Tool Gun viewmodel FOV

`gmod_tool` 自身以及 `gmod_tool/stools` 里没有 viewmodel FOV 设置。它继承
`weapon_base` 的 `SWEP.ViewModelFOV = 62`，因此不跟随 `viewmodel_fov` ConVar。

搜索 tool stool 时看到的两个 `fov` 都不是这个用途：

- `lamp.lua` 的 `lamp_fov` 是灯光实体的光照 FOV；
- `duplicator/icon.lua` 的 `FOV` 是 duplicator 图标相机的 FOV。

最终适配在 `FpbFovSync:SyncActiveWeapon` 中：

- 当前武器是 `gmod_tool` 时，保存原始 `weapon.ViewModelFOV`；
- 每次 `SyncActiveWeapon` 将它设为当前 `FpbViewState:GetFov()`；
- 切换武器或 `Stop()` 时恢复原值；
- ARC9 仍走原有的 `GetViewModelFOV()` 临时包装，两者互不影响。

## 4. 排查经验

- 不要仅根据“缩放 API 看起来无效”就否定整个方向。先确认隐藏集合、权重边界、姿势
  来源和设置生命周期；Breen 的头部边界问题在 `Head1`、`Neck1` 与 `Spine4` 上。
- `ManipulateBoneScale` 是持久 manipulation。区分“操作没有持久化”和“每轮覆盖的矩阵
  需要重新带入缩放”。
- 第一人称看不到的几何问题，在镜子/RT Camera 里可能可见；如果参考实现依赖“镜头后
  方”隐藏，它也只能保证主镜头，不保证镜像视角。
- 分支实验要基于 `main` 或只 cherry-pick 需要的提交。早期实验分支删掉了 main 上的
  `IsBodyBoneHidden*`，不仅造成 diff 噪声，也掩盖了真实问题。
- 载具退出这类时序 seam，不要只在缩放/渲染顺序上打补丁；让整个第一人称表示经历一次
  active 生命周期切换，原生状态本身就是最安全的中间态。
- 普通 SWEP 的 `ViewModelFOV` 是武器字段，不是 `viewmodel_fov` ConVar；调试 FOV 时
  先确认实际读取的是哪一个来源。
