# FirstPersonBody 对外 API

日期：2026-12-26

本文档面向本机生态中与 FPB 配合的客户端 addon（例如 GHM PhysBlood），说明可以依赖的公共对象、查询方法、hook 事件、实体生命周期和迁移注意点。

项目定位见 [project-positioning.md](project-positioning.md)。这些接口不是面向整个 Workshop 的稳定公共 API 承诺。

项目内部实现见 [current-implementation.md](current-implementation.md)，手骨推导见 [hand-bone-ssot.md](hand-bone-ssot.md)，时序见 [naming-and-frame-timing.md](naming-and-frame-timing.md)，历史排查经验见 [pitfalls.md](pitfalls.md)。全部文档入口见 [docs/README.md](README.md)。

## 基本约定

- 仅客户端可用：读取 `CLIENT`，并使用 `FirstPersonBody` 全局对象。
- `FirstPersonBody` 在 autorun 初始化阶段可能尚不存在；使用前先判断：

```lua
local fpb = FirstPersonBody
if not fpb then return end
```

- 所有 FPB 实体都是 clientside prop，不是持久实体。任何保存的引用在使用前都用 `IsValid` 检查。
- 不要修改 FPB prop 的模型、父级、骨骼 scale 或移除它；需要挂效果时，记录实体与骨骼名，并通过事件在表示切换时迁移。
- 以 `_` 开头的方法和字段（如 `_EnsureBody`、`_EnsureHands`、`_SyncBody`、`_SyncHands`、`_CalcView`、`_Shutdown`、`_GetMappingInfo`）以及 `FirstPersonBody.*` 内部 hook ID 属于 FPB 自用接口，外部 addon 不应调用或覆盖。

## 完全禁用开关

```text
fpb_disabled 0   -- 正常启用（默认，客户端存档 ConVar）
fpb_disabled 1   -- 完全禁用 First Person Body
```

- `fpb_disabled 1` 可以在运行中立即生效：runtime 会移除 FPB 的 `Think` /
  `RenderScene` / `CalcView` / `CalcViewModelView` / `CreateMove` hooks，清理 `FpbBody` /
  `FpbHands`，恢复 `cl_drawownshadow`，停止 FOV 同步并恢复进入 FPB 前的 `viewmodel_fov` 值，
  还原 ARC9 `GetViewModelFOV` 包装，重置瞄准补偿。此时 `_G.FirstPersonBody` 为 `nil`。
- `fpb_disabled 0` 会重新创建应用并注册 hooks，不需要重连。
- `FirstPersonBody.Config` / `Config.Enabled` 已移除；启用状态统一由 `fpb_disabled` 决定，
  禁用时按“未安装 FPB”处理（全局对象为 `nil`）。

`fpb_disabled 1` 在启动时就已保存时，FPB 的运行时／App 功能模块不会被 `include`；仍保留
`fpb_disabled` 和用于运行时重新启用的 change callback。`fpb_disabled` 带 userinfo 标志，服务器
可读取该玩家的禁用状态。独立的共享 autorun 仍会加载：

- hull 偏移 autorun 会挂一个轻量 `Think`，但禁用时不会创建 hull ConVar，还会把已应用的偏移恢复
  为基线。
- 身体体力 autorun 会加载共享配置并创建 `fpb_stamina_*` ConVar，以便服务端 timer 和双端冲刺门
  读取配置；但 `fpb_disabled = 1` 时门控不生效，服务端会清空该玩家的私有体力状态并把同步值恢复
  为满体力／未耗尽。此时 `FpbStamina.IsEnabledFor` 和 `IsExhausted` 返回 `false`。

运行中先启用再禁用时，已创建的模块 ConVar 会保留，但不会挂载 FPB App 的功能 hook，也不会创建
Body/Hands 实体。该值保存到客户端配置，测试完后记得设回 `0`。

## 第一版体力资源 API

第一版移动资源只维护身体体力，并把耗尽作为禁止冲刺的二值门。范围、服务端权威和完整参数见
[movement-stamina.md](movement-stamina.md)。

```lua
FpbStamina.IsEnabledFor(ply) -- 身体体力模块是否对该玩家启用
FpbStamina.Get(ply)          -- 同步的身体体力值
FpbStamina.IsExhausted(ply)  -- 当前耗尽锁存；模块未启用时返回 false
```

- 三个函数在客户端和服务端都可调用；客户端读取的是服务端同步状态。
- 资源数值在 NW2Float `fpb_stamina`，锁存在 NW2Bool `fpb_stamina_exhausted`。这些是只读观察字段，
  外部 addon 不应直接写；当前没有设置体力或强制解除耗尽的公共 API。
- `fpb_disabled = 1` 或 `fpb_stamina_enabled = 0` 时，服务端清掉私有状态并恢复为满体力／未耗尽，
  `IsEnabledFor`、`IsExhausted` 返回 `false`。

## 公开对象与方法

### `FirstPersonBody:GetBody()`

```lua
---@return Entity|nil
```

返回当前的第一人称 Body clientside prop，或者在未创建/已被清理时返回 `nil`。

- Body 使用 LocalPlayer 当前模型，骨骼矩阵直接复制 Player。
- 在正常第一人称、载具中或 Hands provider 不可用时，Body 都可能存在；是否隐藏手臂取决于当前表示状态。
- 当前第一人称 Body 固定隐藏 `ValveBiped.Bip01_Neck1` 子树，在 `BuildBonePositions` 中复制 Player 当前姿势后把隐藏骨的矩阵 scale 写为 0；该隐藏只作用于 Body，不修改 Player 骨骼、Attachment 或命中判定。
- 不要调用 `GetBody():Remove()`。

### `FirstPersonBody:GetHands()`

```lua
---@return Entity|nil
```

返回当前的 `FpbHands` clientside prop，或者返回 `nil`。

- 正常第一人称且双模型 mapping 有效时存在。
- 载具中、第一人称 inactive、`Player:GetHands()` 无效、mapping 校验失败或 `FpbHands` 无法创建时为 `nil`。
- 不要修改其骨骼/scale，也不要把它当作永久有效的实体保存。

### `FirstPersonBody:IsFirstPersonActive(ply)`

```lua
---@param ply Player|nil
---@return boolean
```

查询 FPB 的第一人称表示是否应该工作。以下任一条件成立时返回 `false`：

- 玩家无效或已死亡
- `ply:ShouldDrawLocalPlayer()` 为真（第三人称）
- 玩家处于观察者模式
- 玩家有有效 ragdoll entity

注意：载具中通常仍返回 `true`；载具只切换 Body/Hands 的手部表示，不取消 Body/相机。离开载具时
会先拆除当前第一人称表示并在下一帧重建，在这一帧的重建间隔内返回 `false`。

### 头部隐藏与 Body 隐藏骨查询

FPB 在第一人称 Body 上固定查找 `ValveBiped.Bip01_Neck1` 并隐藏它的完整子树。头部使用零缩放
矩阵：在 `BuildBonePositions` 中先复制 Player 当前姿势，再通过 `SetBoneMatrix` 写入 scale 为 0
的矩阵，不使用 NaN。手骨仍由 Hand mapping 的 NaN bone scale 隐藏并使用独立的隐藏集合。它只
影响 Body 的视觉几何，不修改 Player 骨骼、Attachment 或服务端命中判定。

当前 Body 的隐藏规则包括手骨（由 Hands/Body mapping 推导）和固定的 `Neck1` 子树。
所有隐藏规则通过下面的只读查询暴露，不暴露 FPB 的内部骨骼表；`ent`/`bone` 的约定与手骨查询相同。

| 方法 | 语义 | 受 active/载具影响 |
|---|---|---|
| `IsBodyBoneHidden(ent, bone)` | 当前 FpbBody 上实际被隐藏的骨集合（手骨、头骨及未来所有 Body 隐藏规则的并集） | 是 |
| `IsBodyBoneHiddenStatic(ent, bone)` | 对当前 Player/Body 模型，FPB 应用隐藏规则时“会被隐藏”的集合，不要求 Body 存在 | 否 |

- `IsBodyBoneHidden` 用于命中当时决定目标实体；它不检查 mappable，调用方应先判断 Hands 路由。
- `IsBodyBoneHiddenStatic` 依赖当前 Player/Body 模型与已注册的 Hands 模型拓扑；Hands 拓扑首次建立前，
  手骨来源的隐藏骨返回 `false`，头部子树仍按 `eyes` 附件骨计算。
- 无效实体、空模型、越界/非整数索引或不存在的骨名都返回 `false`，不会抛出错误。
- 激活时 FPB 会在触发 `FirstPersonActiveChanged` 前先应用手骨与头部隐藏，因此在 activation
  callback 里对新 Body 调用 `IsBodyBoneHidden` 也能得到正确的隐藏集合。

推荐的路由规则：

```text
bone 当前可 mappable 到 FpbHands -> FpbHands
否则 IsBodyBoneHidden(player/body, bone) -> Player（不可见，不挂到 Body）
否则 -> FpbBody
```

### 手骨查询

手骨查询只保留两个：

- `ent`：有效的带骨骼实体，通常是 `LocalPlayer()` 或 FpbBody。
- `bone`：骨骼索引，或该实体上的骨骼名字符串。

无效实体、空模型、越界或非整数索引、不存在的骨名都会返回 `false`，不会抛错。

| 方法 | 语义 | 受 active/载具影响 |
|---|---|---|
| `IsHandBoneMappableStatic(ent, bone)` | 静态可映射交集 `Mappable = H_sub ∩ B_sub`，唯一承诺可按同名骨切换/remap 的集合 | 否 |
| `IsHandBoneMappable(ent, bone)` | 当前 active 且可映射到 FpbHands；要求第一人称 active、非载具、FpbHands 存在、骨属于 Mappable | 是 |

旧的 `IsHandBone`（`IsHandBoneMappable` 的别名）和 `IsHandBoneStatic`（更宽的手区域）已移除。

#### 推荐使用方式

- 需要决定“这个命中点当前是否应 remap 到 FpbHands”时：
  - `IsHandBoneMappable`。
- 需要做同名骨 remap 的静态判断时：
  - `IsHandBoneMappableStatic`。

典型样例：

```lua
local p = LocalPlayer()

local canRemapByBoneName = FirstPersonBody:IsHandBoneMappableStatic(p, bone)
local shouldTargetHandsNow = FirstPersonBody:IsHandBoneMappable(p, bone)
```

对 `df_hackclaw_arms.mdl` 的预期（其他 Hands 模型按实际骨架推导）：

| 骨骼 | MappableStatic | 正常第一人称 active |
|---|---|---|
| `ValveBiped.Bip01_L_UpperArm` | true | true |
| `ValveBiped.Bip01_L_Elbow` | false | false |
| `ValveBiped.Bip01_Spine4` | false | false |

`IsHandBoneMappableStatic` 的静态语义是“不依赖 active/载具/实体当前是否存在”，但它依赖：

- 当前 LocalPlayer/Body 模型；
- 已经注册的 FpbHands 模型拓扑。

Hands 模型第一次成功创建并分析后，缓存会保留；即使之后进入载具清空了 `FpbHands`，静态查询仍然可用。在 Hands 拓扑首次建立之前，静态查询返回 `false`。当玩家模型改变时，映射会按新 Body 模型重新计算。Hands 模型不写死：`FpbHands` 使用 `Player:GetHands():GetModel()`；源 Hands 模型变化时会重建 prop，并按新 Hands 模型重新推导映射。

### 相机 ConVar

这两个客户端 ConVar 会影响 `FpbCalcView:Calculate` 传给 gamemode 的相机参数：

| ConVar | 默认值 | 说明 |
|---|---|---|
| `fpb_eye_origin_forward_offset` | `0` | 从当前相机基点沿相机 forward 移动原点的距离，范围 -32–32；负数表示反方向偏移，0 不使用偏移 |
| `fpb_debug_native_camera_origin` | `0` | 设为 `1` 时把相机基点从 eyes 附件改为 `ply:EyePos()`，前向 offset 仍生效；默认 `0` 保持 eyes 附件基点 |
| `fpb_aim_smoothing_tau` | `0` | 可选 aim angle 一阶平滑的时间常数（秒），范围 0–0.25；`0` 保持精确补偿，正数会让高速转动的射击方向滞后于屏幕中心 |
| `fpb_camera_znear` | `0` | 0 沿用 CalcView 传入的 znear；正数覆盖传给 `gamemode:CalcView` 的 znear，范围 0–64 |
| `fpb_camera_zfar` | `0` | 0 沿用 CalcView 传入的 zfar；正数覆盖传给 `gamemode:CalcView` 的 zfar，范围 0–65536 |
| `fpb_body_shadow` | `1` | 第一人称 active 时让本地 Player 使用自身阴影（临时设置 `cl_drawownshadow 1`）；0 不启用，退出 active 或 Shutdown 时恢复此前值 |
| `fpb_vehicle_yawlock` | `1` | 载具内限制 `CUserCmd` 的 yaw，围绕 EC2 风格的渲染身体中心夹紧，防止回头把脖子/身体转进相机；0 关闭 |
| `fpb_vehicle_yawlock_max` | `65` | 载具 yaw 限制的最大偏转角度，单位度，范围 5–180 |
| `fpb_log_level` | `warn` | FPB 日志打印等级：`trace`、`debug`、`info`、`warn`、`error`；默认 `warn`，可存档 |

注意：已经保存在本机 config 中的旧值不会被新的默认值自动覆盖；如需恢复默认，显式将对应
ConVar 设为 `0`。

### Hull 偏移 ConVar（实验）

这三个客户端存档 ConVar 同时带 userinfo 标志，服务器通过 `Player:GetInfoNum` 读取同一玩家的
值。客户端在自己的 realm 修改 `LocalPlayer` 的 hull，服务器对每个玩家应用其客户端给出的值，
两端都调用 `Player:SetHull` / `Player:SetHullDuck`。需要服务器也安装本 addon。

| ConVar | 默认值 | 说明 |
|---|---|---|
| `fpb_hull_offset_x` | `0` | 给站立与蹲姿 hull 的 `mins.x` 与 `maxs.x` 同时加上的偏移，范围 -64–64 |
| `fpb_hull_offset_y` | `0` | 给站立与蹲姿 hull 的 `mins.y` 与 `maxs.y` 同时加上的偏移，范围 -64–64 |
| `fpb_hull_offset_z` | `0` | 给站立与蹲姿 hull 的 `mins.z` 与 `maxs.z` 同时加上的偏移，范围 -64–64 |

- 偏移方向是 `Player:SetHull` 的玩家原点 mins/maxs 轴；Source 的玩家移动 hull 是世界轴向 AABB，
  不会随 view/yaw 旋转。因此 X/Y 不是“面前/右手边”的相机相对方向（+Z 仍是向上）。
- 第一次出现非零偏移时，每个玩家（服务器/客户端各自实体）把当前站立与蹲姿 hull 存为基线；
  之后每次计算 `基线 + 偏移`，三个值都回到 0 时恢复基线并清除记录。
- 这是手动实验开关，不做墙壁 trace 或自动包围盒调整。
- `fpb_disabled = 1` 时，客户端和服务器都会把该玩家的 hull 恢复为基线，不再应用偏移；
  hull 偏移的共享 autorun 仍会加载一个轻量的 `Think`，但禁用时不会创建 hull ConVar。

## 事件

### `FirstPersonBody.HandBoneVisibilityChanged`

```lua
hook.Run("FirstPersonBody.HandBoneVisibilityChanged", player, change)
```

表示 Body 手骨隐藏/显示状态以及 FpbHands provider 发生切换。Hands provider 变为可用/不可用或
mapping 校验结果变化时会触发它。进入载具仍会触发 `hidden = false`；离开载具改为下一节的
`FirstPersonActiveChanged` 先停用再重建流程，不再触发本事件。

`change` 字段（类型 `FpbHandBoneVisibilityChange`）：

| 字段 | 类型 | 说明 |
|---|---|---|
| `player` | `Player` | LocalPlayer |
| `hidden` | `boolean` | 新状态：`true` 表示 Body 手区域隐藏、Hands 成为 active provider；`false` 表示 Body 手臂可见 |
| `previousHidden` | `boolean` | 之前状态 |
| `body` | `Entity?` | 当前 FpbBody |
| `hands` | `Entity?` | 新状态下 active 的 FpbHands；`hidden = false` 时为 `nil` |
| `previousHands` | `Entity?` | 旧 FpbHands；`hidden = true`，即 Hands 成为 provider 时为 `nil` |
| `source` | `Entity?` | 应迁移效果数据的源实体 |
| `target` | `Entity?` | 新表示的归属实体 |

时序：

- **`hidden = true`**（非载具状态下 Hands 重新可用等）：
  - `body` 与新 `hands` 有效；
  - `source = body`，`target = hands`；
  - callback 内可把旧 Body 上的 hand-region 效果迁移到 `hands`；
  - 只有 Mappable 骨有同名 Hands 目标。
- **`hidden = false`**（进入载具、Hands 不可用等）：
  - `previousHands`（若有）在 callback 内仍然有效；
  - `source = previousHands`，`target = body`；
  - callback 返回后 FPB 才调用 `FpbHands:Clear()`；
  - 可在 callback 内把旧 Hands 效果迁移回 Body。

事件在 `Think` 阶段同步触发。不要把 `previousHands` 保存到 callback 返回之后继续使用。

示例：

```lua
hook.Add("FirstPersonBody.HandBoneVisibilityChanged", "my_addon", function(player, change)
    if not IsValid(player) or player ~= LocalPlayer() then return end
    if not IsValid(change.source) or not IsValid(change.target) then return end

    -- 按骨骼名把自己的 wounds/emitters/decals 从 source 迁移到 target。
end)
```

### `FirstPersonBody.FirstPersonActiveChanged`

```lua
hook.Run("FirstPersonBody.FirstPersonActiveChanged", player, change)
```

覆盖第一人称表示的清理与恢复，包括死亡、观察者、布娃娃、第三人称，以及离开载具后的
拆除/重建。

`change` 字段（类型 `FpbFirstPersonActiveChange`）：

| 字段 | 类型 | 说明 |
|---|---|---|
| `player` | `Player` | LocalPlayer |
| `active` | `boolean` | 新 active 状态 |
| `previousActive` | `boolean` | 之前 active 状态 |
| `body` | `Entity?` | active 时的新 FpbBody；deactivation 时为 `nil` |
| `hands` | `Entity?` | active 时的新 FpbHands；deactivation 时为 `nil` |
| `previousBody` | `Entity?` | 旧 FpbBody；callback 内仍有效 |
| `previousHands` | `Entity?` | 旧 FpbHands；callback 内仍有效 |
| `target` | `Entity?` | deactivation 为 player；activation 为 new Body |

时序：

- **active → suppressed**：
  1. 旧 Body/Hands 设为 `NoDraw`
  2. 发出事件，`previousBody` / `previousHands` 在 callback 内有效
  3. callback 返回后才清理 Body/Hands
- **suppressed → active**：
  1. 先创建新 Body/Hands
  2. 再发出事件，`body` / `hands` 有效
- 服务器首次加载后的初始激活不一定触发事件；它表示一次真实状态切换。
- 离开载具时先触发一次 deactivation：旧 Body/Hands 在 callback 内有效，callback 返回后清理；
  当前帧不再创建第一人称表示。下一帧重新创建 Body/Hands、隐藏手骨并触发 activation。
  因此卡顿期间显示的是原生第一人称画面。
- 事件在 `Think` 阶段同步触发；不要在 callback 返回后继续使用 old entities。

示例：

```lua
hook.Add("FirstPersonBody.FirstPersonActiveChanged", "my_addon", function(player, change)
    if not IsValid(player) or player ~= LocalPlayer() then return end

    if change.active then
        -- 新的 FPB 表示：change.body / change.hands
        return
    end

    -- 清理前迁移：旧 Body/Hands -> change.target（player）
end)
```

## 状态速览

| 场景 | `IsFirstPersonActive` | FpbBody | FpbHands | `hidden` | `IsHandBoneMappable` |
|---|---|---|---|---|---|
| 正常第一人称，映射有效 | true | 有效 | 有效 | true | Mappable 骨 |
| 载具中 | true | 有效 | nil | false | false |
| 刚离开载具、等待下一帧重建 | false | nil | nil | 不适用 | false |
| Hands 不可用/映射失败 | true | 有效 | nil | false | false |
| 死亡/观察者/布娃娃/第三人称 | false | nil（清理后） | nil | 不适用 | false |

静态查询（`IsHandBoneMappableStatic`、`IsBodyBoneHiddenStatic`）在上述状态中不随 active/载具变化；Hands 相关的静态结果仍要求对应模型对 mapping 已建立。

## 给血液/命中效果 addon 的建议

1. 用 `IsHandBoneMappable` 判断当前命中是否应 remap 到 `FpbHands`。
2. 用 `IsHandBoneMappableStatic` 判断是否真的存在同名 Hands 骨。
3. 对 `FpbHands`/`FpbBody` 的伤害数据按骨骼名管理；不要缓存索引跨实体转换。
4. 在 `HandBoneVisibilityChanged` 与 `FirstPersonActiveChanged` 的 callback 内完成旧实体数据迁移，callback 返回后旧实体可能被清理。
5. 对 `BoneToLocal` / `BoneToWorld` 得到的坐标做 NaN 检查；FPB 的拓扑/映射 API 不保证任意模型在运行时的骨骼矩阵一定有效。
6. 用 `IsBodyBoneHidden` 检查 Body 骨当前是否被隐藏：不可映射但被隐藏的骨路由回 Player，不要挂到不可见的 Body 骨；这比按头骨/颈骨名称判断更通用。

## 兼容性说明

- 旧的 `HAND_BONE_ROOT_NAMES` 静态 park 列表已移除，不再作为公共依赖。
- `IsHandBone` 与 `IsHandBoneStatic` 已移除，只保留 `IsHandBoneMappable` 与 `IsHandBoneMappableStatic`。
- `FirstPersonBody.Config` / `Config.Enabled` 已移除；启用状态统一使用 `fpb_disabled`。
- 内部生命周期方法改为 `_` 前缀（如 `_EnsureBody`、`_SyncBody`、`_CalcView`、`_Shutdown`），不属于外部 API。
- 两个 hook 事件名、字段名与“旧实体在 callback 内保持有效”的保证保持稳定；新增字段属于兼容扩展。
- FPB 只提供客户端公共 API；不存在服务器侧等价对象。
