# 手骨边界 SSOT 与公共 API

日期：2026-12-23

## SSOT 位置

唯一的定义位于：

```text
lua/first_person_body/client/body/fpb_hand_bones.lua
```

模块级常量 `HAND_BONE_ROOT_NAMES` 是根骨名称列表；`FpbHandBoneSet:GetBoneSet(ent)`
对传入实体自己的模型做一次骨架解析，并对每个根骨递归加入所有子骨。`FpbBody` 的手骨
隐藏/显示逻辑和公共 `FirstPersonBody:IsHandBone` API 共用同一个 `FpbHandBoneSet` 实例、
同一份按模型缓存的结果。

`ValveBiped.Bip01_*` 根骨名称的完整列表见 `HAND_BONE_ROOT_NAMES`，按解剖区域可概括为：

- 左右两侧的 `Trapezius`、`Bicep`、`Shoulder`、`Elbow`、`Wrist`、`Ulna`
- 左右两侧的 `Clavicle`、`UpperArm`、`Forearm`、`Hand`
- 左右两侧的 `Finger0`～`Finger4` 及其 `1`、`2` 子段骨

边界语义是：

```text
hand bones = union(root + all descendants of root)  （递归 GetChildBones）
```

根骨或子骨在当前模型上不存在时会跳过，不会报错。子骨闭包让同模型的
“`IsHandBone` 返回 true”与“`FpbBody` 实际隐藏”严格使用同一个索引集合。

### 明确不属于手骨的骨骼

头、颈、hair、躯干和腿骨不属于此边界。特别是：

- `ValveBiped.Bip01_Spine4`：不是手骨
- `ValveBiped.Bip01_Head1`：不是手骨
- `ValveBiped.Bip01_Neck1`：不是手骨
- `ValveBiped.Bip01_Hair1`：不是手骨

这些骨骼不在 `HAND_BONE_ROOT_NAMES` 中，且在当前 ValveBiped 骨架中不是任何手臂根骨的
后代。若自定义模型的骨架把其中某根骨放到手臂根骨的子树下，需要先审查该模型的边界，
不能把这种错误层级当作手骨规则固化。

## 公共 API

方法挂在全局 `FirstPersonBody` 应用对象上：

```lua
---@param ent Entity Any valid entity with a skeleton (usually LocalPlayer()).
---@param bone integer|string Bone index, or a bone name resolved on `ent`.
---@return boolean
function App:IsHandBone(ent, bone)

---@param ent Entity Any valid entity with a skeleton (usually LocalPlayer()).
---@param bone integer|string Bone index, or a bone name resolved on `ent`.
---@return boolean
function App:IsHandBoneStatic(ent, bone)
```

实现位置：`lua/autorun/client/first-person_body.lua` 的 `App:IsHandBone`。静态手骨集合
查询由 `FpbHandBoneSet:IsHandBone(ent, bone)` 完成；公开 API 在其上增加“当前 active
hand representation”判断。

### `IsHandBone`：当前 active 手骨表示

语义：

- 只有当第一人称处于 active 状态、不在载具中、且 `FpbHands` ClientProp 存在时才可能返回
  `true`。死亡、观察者、布娃娃、第三人称、`Config.Enabled == false`、载具中或
  `FpbHands` 不存在时一律返回 `false`。
- 在以上 active 前提下，只有骨骼属于静态根骨/子树闭包才返回 `true`。
- `ent` 可以是 `Player`、Body、或任何带骨骼的实体；使用 `ent` 自己的模型骨架解析规则。
- `bone` 可以是骨骼索引，或要通过 `ent:LookupBone(boneName)` 解析的骨骼名字符串。
- `ent` 无效、模型为空、索引越界或为非整数、骨名不存在时返回 `false`，不抛 Lua 错误。
- 不访问引擎 hands 实体，不修改 `ent`；不会把内部缓存表暴露给外部。

这个语义是给外部 remap 消费者的“当前应映射到 `FpbHands` 还是 `FpbBody`”查询：正常
第一人称持枪时手骨返回 `true`（应使用 `FpbHands`）；载具中手骨在 Body 上可见且
`FpbHands` 被清除，因此返回 `false`（应使用 `FpbBody`）。

### `IsHandBoneStatic`：静态手骨边界

`IsHandBoneStatic(ent, bone)` 只查询 `ent` 自身的模型骨架是否属于 SSOT 根骨/子树闭包，
完全不受当前 active、载具、`Config.Enabled`、Body/Hands 是否存在影响。它适合在载具中记录
Body 上的 `E.Impact` 时先按静态手骨边界过滤；之后离开载具时再由 active 事件决定如何迁移。

它同样接受索引或骨名，无效输入返回 `false`，不会暴露内部缓存表。

### 调用示例

```lua
-- 直接查询玩家模型上的手骨
local isHand = FirstPersonBody:IsHandBone(
    LocalPlayer(),
    "ValveBiped.Bip01_L_Hand"
)

-- 血液 addon 按命中骨骼分流（核心逻辑示意）
local player = LocalPlayer()
local hitBone = hitBoneIndexOrName
local targetEntity
if FirstPersonBody:IsHandBone(player, hitBone) then
    targetEntity = FirstPersonBody:GetHands()
else
    targetEntity = FirstPersonBody:GetBody()
end
```

`FpbBody` 和 `FpbHands` 可能使用不同模型，同名骨骼的索引与绑定姿势不必相同。不要在血液
addon 中复制骨名表，也不要假设 `player` 的索引能直接用于 `FpbHands`；必须对实际查询的
实体调用 `FirstPersonBody:IsHandBone(ent, bone)`。例如 PhysBlood 在命中手骨时根据该 API
决定是否把命中点/方向通过同名骨骼 remap 到 `FpbHands`；载具中 API 返回 `false`，血液会
直接走 `FpbBody`。

### 手骨可见性变更 hook

当手骨隐藏状态因载具切换而实际变化时，FPB 发出：

```lua
hook.Run("FirstPersonBody.HandBoneVisibilityChanged", player, change)
```

`change` 字段（LuaLS 类型 `FpbHandBoneVisibilityChange`）：

| 字段 | 类型 | 说明 |
|---|---|---|
| `player` | `Player` | LocalPlayer |
| `hidden` | `boolean` | 新的手骨隐藏状态 |
| `previousHidden` | `boolean` | 之前的状态 |
| `body` | `Entity` | 当前 FpbBody |
| `hands` | `Entity?` | 新状态下 active 的 FpbHands；进入载具时为 nil |
| `previousHands` | `Entity?` | 旧 FpbHands；进入载具时在 callback 内仍有效 |
| `source` | `Entity?` | 应从此实体把 wounds/emitters remap 走的源实体 |
| `target` | `Entity?` | 现在拥有可见手部表示的实体 |

事件时序：

- **进入载具**：`hidden = true → false`，Body 手臂先恢复可见；`previousHands` 仍有效；
  callback 返回后 FPB 才调用 `FpbHands:Clear()`。`source = previousHands`，`target = body`。
- **离开载具**：`hidden = false → true`，FPB 先创建新的 `FpbHands` 并隐藏 Body 手骨；
  `hands` 在 callback 内有效。`source = body`，`target = hands`。
- 首次激活、死亡/观察者/第三人称清理不会发此事件（没有 vehicle hidden 状态切换）。
- callback 在 `Think` 期间同步执行；进入载具时不要保存 `previousHands` 到 callback 之后继续使用。

调用示例：

```lua
hook.Add("FirstPersonBody.HandBoneVisibilityChanged", "PhysBloodFpbVehicle", function(player, change)
    if not IsValid(change.source) or not IsValid(change.target) then return end
    -- 将 change.source 上按手骨名索引的 wounds/emitters
    -- remap 并合并到 change.target（由 blood addon 实现）。
end)
```

### 第一人称表示变更 hook

当第一人称表示从 active 变为 suppressed，或从 suppressed 恢复为 active 时，FPB 发出：

```lua
hook.Run("FirstPersonBody.FirstPersonActiveChanged", player, change)
```

`change` 字段（LuaLS 类型 `FpbFirstPersonActiveChange`）：

| 字段 | 类型 | 说明 |
|---|---|---|
| `player` | `Player` | LocalPlayer |
| `active` | `boolean` | 新的 active 状态 |
| `previousActive` | `boolean` | 之前的 active 状态 |
| `body` | `Entity?` | active 时的新 FpbBody；deactivation 时为 nil |
| `hands` | `Entity?` | active 时的新 FpbHands；deactivation 时为 nil |
| `previousBody` | `Entity?` | 旧 FpbBody；callback 内仍有效 |
| `previousHands` | `Entity?` | 旧 FpbHands；callback 内仍有效 |
| `target` | `Entity?` | 新目标：deactivation 为 player；activation 为 new Body |

时序：

- **active → suppressed**（死亡、观察者、布娃娃、第三人称、`Config.Enabled == false` 等）：
  - 先把旧的 Body/Hands 设置为 `NoDraw`
  - 触发事件，`previousBody` / `previousHands` 在 callback 内仍然有效，`target = player`
  - callback 返回后才调用 `_body:Clear()` / `_hands:Clear()`
- **suppressed → active**：先创建新的 Body/Hands，再触发事件；`body` / `hands` 在 callback 内有效，
  `target = body`。
- 初始第一次激活（尚未经历 active 状态变化）不触发；之后每次实际 active 状态切换触发一次。
- callback 在 `Think` 期间同步执行，事件返回后旧实体才会被清理；不要保存 deactivation 的旧实体引用。
- 载具切换不改变 `IsFirstPersonActive`，使用 `FirstPersonBody.HandBoneVisibilityChanged` 事件。

调用示例：

```lua
hook.Add("FirstPersonBody.FirstPersonActiveChanged", "PhysBloodFpbState", function(player, change)
    if change.active then
        -- 使用 change.body / change.hands 作为新的表示
        return
    end

    if IsValid(change.previousBody) or IsValid(change.previousHands) then
        -- 在 callback 返回前把旧 Body/Hands 上的血液迁移到 change.target（player）
    end
end)
```

## 缓存与骨骼遍历

- `FpbHandBoneSet` 内部以模型字符串为 key 缓存 `table<boneIndex, boolean>`。
- 每个模型第一次查询时才执行 `LookupBone` 和 `GetChildBones` 递归；之后都直接读取缓存。
- 正常第一人称模式：`FpbBody` 用同一集合把手臂/手骨子树的 `ManipulateBoneScale` 设为
  `Vector(nan, nan, nan)`，让这些骨的顶点直接隐藏；`_BuildBonePositions` 使用缓存的
  “非手骨索引列表”，手骨完全跳过，不再做矩阵读写。
  （官方的 `ManipulateBoneScale` 示例说明：0 缩放会把顶点捏在一起，NaN 缩放才会隐藏顶点。）
- 载具模式：不再隐藏 Body 手骨，恢复 scale 为 `Vector(1, 1, 1)`，并把同步索引列表切回
  全部骨骼，让 Body 的复制手臂可见；同时调用 `FpbHands:Clear()`，不使用独立 hands prop。
- 模式切换时清空同步索引缓存，下一次 `BuildBonePositions` 按新模式重建；模型首次创建时
  也执行一次 `GetBoneSet` 和可见性设置。不会在每帧重新 `LookupBone` 或递归子骨。
- `FirstPersonBody:IsHandBone` / `IsHandBoneStatic` 都是只读查询；Body 和外部 addon 共享同一个缓存实例。
  缓存表没有公共访问方法，外部 addon 不应通过内部字段读取或修改它。

## 游戏内验证

在单人游戏或本地服务器中、FPB 启用且 Body 已生成后运行。下面命令使用客户端 Lua；
如果控制台需要显式指定客户端，请使用 `lua_run_cl`。

### 1. 骨骼分类

以下分类测试在**正常第一人称、非载具、`FpbHands` 存在**时执行；载具中的预期不同（见第 4 节）。

```text
lua_run_cl local p=LocalPlayer(); for _,n in ipairs({"ValveBiped.Bip01_L_Hand","ValveBiped.Bip01_L_UpperArm","ValveBiped.Bip01_L_Finger1","ValveBiped.Bip01_Spine4","ValveBiped.Bip01_Head1","ValveBiped.Bip01_Neck1","ValveBiped.Bip01_Hair1"}) do print(n, FirstPersonBody:IsHandBone(p,n), FirstPersonBody:IsHandBone(p,p:LookupBone(n))) end
```

预期（模型上存在这些骨骼时）：

- `L_Hand`、`L_UpperArm`、`L_Finger1`：`true`
- `Spine4`、`Head1`、`Neck1`、`Hair1`：`false`
- 骨名与 `LookupBone` 后得到的索引两种调用方式结果相同

> `Hair1` 不是所有玩家模型都有；若骨名为 `nil`，名字查询应返回 `false`（不报错）。

### 2. 无效输入

```text
lua_run_cl local p=LocalPlayer(); print("nilEnt", FirstPersonBody:IsHandBone(nil, "ValveBiped.Bip01_L_Hand")); print("badEnt", FirstPersonBody:IsHandBone({}, "ValveBiped.Bip01_L_Hand")); print("neg", FirstPersonBody:IsHandBone(p, -1)); print("oob", FirstPersonBody:IsHandBone(p, p:GetBoneCount() + 100)); print("float", FirstPersonBody:IsHandBone(p, 1.5)); print("badName", FirstPersonBody:IsHandBone(p, "NoSuchBone__"))
```

上述调用全部应返回 `false`，控制台不应出现 Lua 错误。

### 3. API 与实际隐藏集合一致（正常第一人称）

在正常第一人称、`FpbHands` 可用时，等待 Body 创建完成后读取其手骨操作 scale：

```text
lua_run_cl local p=LocalPlayer(); local b=FirstPersonBody:GetBody(); if not IsValid(b) then print("no body") return end; local function isnan(x) return x~=x end; local bad=0; for i=0,p:GetBoneCount()-1 do local api=FirstPersonBody:IsHandBone(p,i); local scale=b:GetManipulateBoneScale(i); local hidden=scale~=nil and isnan(scale.x) and isnan(scale.y) and isnan(scale.z); if api~=hidden then bad=bad+1; print("mismatch",i,p:GetBoneName(i),api,scale) end end; print("hand-bone hide mismatches",bad)
```

预期输出：

```text
hand-bone hide mismatches 0
```

这是因为 `FpbBody` 隐藏手骨使用的索引集合就是同一个 `GetBoneSet` 返回的表；非手骨复制
玩家骨骼，手骨在 Body 创建时被 NaN scale 隐藏并从同步列表排除。同时可在游戏内确认头、颈、hair
仍然可见，手臂/手部不会在镜头前出现。

### 4. 载具模式

进入载具后运行：

```text
lua_run_cl local p=LocalPlayer(); local b=FirstPersonBody:GetBody(); local bone=p:LookupBone("ValveBiped.Bip01_L_Hand"); local s=b and bone and b:GetManipulateBoneScale(bone); print("inVehicle", p:InVehicle(), "hands", IsValid(FirstPersonBody:GetHands()), "isHandBone", FirstPersonBody:IsHandBone(p, "ValveBiped.Bip01_L_Hand"), "bodyHandScale", s)
```

预期（载具内、第一人称 active）：

- `inVehicle true`
- `hands false`（`FpbHands:Clear()` 后的 `GetHands()` 为 nil）
- `isHandBone false`（命中手骨应映射到 Body）
- `bodyHandScale` 不是 NaN（已恢复 `(1,1,1)`），Body 手臂可见

离开载具后，`FpbHands` 重新创建，`IsHandBone` 恢复为 `true`，Body 手骨重新使用 NaN scale 隐藏。
