# 手骨边界 SSOT 与公共 API

日期：2026-12-23

## SSOT 位置

唯一的定义位于：

```text
lua/first_person_body/client/body/fpb_hand_bones.lua
```

模块级常量 `HAND_BONE_ROOT_NAMES` 是根骨名称列表；`FpbHandBoneSet:GetBoneSet(ent)`
对传入实体自己的模型做一次骨架解析，并对每个根骨递归加入所有子骨。`FpbBody` 的手骨
隐藏逻辑和公共 `FirstPersonBody:IsHandBone` API 共用同一个 `FpbHandBoneSet` 实例、同一份
按模型缓存的结果。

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
```

实现位置：`lua/autorun/client/first-person_body.lua` 的 `App:IsHandBone`，内部委托给
`FpbHandBoneSet:IsHandBone(ent, bone)`。

语义：

- `ent` 可以是 `Player`、Body、或任何带骨骼的实体；使用 `ent` 自己的模型骨架解析规则。
- `bone` 可以是骨骼索引，或要通过 `ent:LookupBone(boneName)` 解析的骨骼名字符串。
- 只有属于上述根骨/子树闭包的骨骼才返回 `true`。
- `ent` 无效、模型为空、索引越界或为非整数、骨名不存在时返回 `false`，不抛 Lua 错误。
- 不依赖 `Config.Enabled`，不依赖 `FirstPersonBody:GetBody()` 或 `GetHands()` 是否存在。
- 不访问引擎 hands 实体，不修改 `ent`；不会把内部缓存表暴露给外部。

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
实体调用 `FirstPersonBody:IsHandBone(ent, bone)`。

## 缓存与骨骼遍历

- `FpbHandBoneSet` 内部以模型字符串为 key 缓存 `table<boneIndex, boolean>`。
- 每个模型第一次查询时才执行 `LookupBone` 和 `GetChildBones` 递归；之后都直接读取缓存。
- `FpbBody:_Create` 对 Body 模型调用一次 `GetBoneSet`，把手臂/手骨子树的
  `ManipulateBoneScale` 设为 `Vector(nan, nan, nan)`，让这些骨的顶点直接隐藏。
  （官方的 `ManipulateBoneScale` 示例说明：0 缩放会把顶点捏在一起，NaN 缩放才会隐藏顶点。）
- `FpbBody:_BuildBonePositions` 第一次执行时根据同一集合缓存“非手骨索引列表”；
  之后每帧只遍历这个列表，手骨完全跳过，不再做矩阵读写，也不会重新 `LookupBone` 或递归子骨。
- `FirstPersonBody:IsHandBone` 是只读查询；Body 和外部 addon 共享同一个缓存实例。
  缓存表没有公共访问方法，外部 addon 不应通过内部字段读取或修改它。

## 游戏内验证

在单人游戏或本地服务器中、FPB 启用且 Body 已生成后运行。下面命令使用客户端 Lua；
如果控制台需要显式指定客户端，请使用 `lua_run_cl`。

### 1. 骨骼分类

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

### 3. API 与实际隐藏集合一致

等待 Body 创建完成后读取其手骨操作 scale：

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
