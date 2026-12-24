# 双模型手骨边界与公共 API

日期：2026-12-24

## 结论

本项目不再维护参考 MOD 遗留的 `HAND_BONE_ROOT_NAMES` park 名单。那份静态名单是因为参考 MOD 没有读取 Hands 模型才需要的。现在 FPB 同时拥有真实的 Body 模型与 Hands 模型，因此手区域由两棵骨架树推导。

核心分层：

```text
Hands 骨架拓扑 → 两条 arm branch → 每支最浅同名骨 boundary
                                      ↓
                       H_sub / B_sub 子树闭包
                                      ↓
          mappable / BodyExclusive / HandsExclusive / hiddenSet
```

- **隐藏集合**是 Body 上的完整子树闭包 `B_sub`，满足“隐藏父骨必须隐藏其后代”。
- **mappable** 是 `H_sub ∩ B_sub` 的同名骨交集，是唯一承诺可切换、可重映射的集合。
- `BodyOnly` / `HandsOnly` 指两侧子树差集；它们不等于 mappable。

## 输入与模型假设

`FpbHandBoneSet` 在 `lua/first_person_body/client/body/fpb_hand_bones.lua` 中。

- Hands 模型来自实际创建的 `FpbHands` ClientProp，其模型取自运行时 `Player:GetHands():GetModel()`，不写死模型名。
- Body 模型来自 LocalPlayer / FpbBody。
- 首次分析 Hands 模型时读取 `GetBoneName` 与 `GetBoneParent`；客户端 prop 会先 `SetupBones`。
- 无效骨名（`__INVALIDBONE__`）会被忽略；重名骨会让该模型分析失败。
- 所有结果按 `(Hands model, Body model)` 缓存。

### 分支识别

1. **恰好 2 个无父根骨**：两个根各自形成一棵 branch。
2. **恰好 1 个根**：沿着唯一子骨向下走，直到第一个子骨数量不是 1 的节点。
   - 必须有恰好 2 个子骨，这两个子树就是 branch。
   - 第一个分叉有 0、3+ 个子骨时失败。
3. 其他根骨数量失败。

一支模型如果是单骨骼、森林根过多、没有一二分叉，都不会被猜成左右手臂。

### 对称性校验

对称性校验只比较 ValveBiped 标准动画骨（`ValveBiped.Bip01_*` 标准骨架名单），
模型自带的非标准辅助骨不参与比较；非标准节点被视为透明，其标准后代归到最近的
标准祖先下再比较形状。两支必须同时满足：

- 标准动画骨子树节点数量相同；
- 忽略骨名和变换后的标准动画骨 rooted tree shape 同构（子形状排序后比较）。

标准动画骨节点数相等但拓扑不同、或节点数不同，都按失败处理。例如 `df_hackclaw_arms.mdl` 的有效命名骨为左右各 19 根，分支从 `Spine4` 后分为 `L_Clavicle` / `R_Clavicle`，应通过校验；`kasumi_blue_arms.mdl` 的原始分支为 21/20，但标准动画骨均为 19/19，多出的 `L_Ulna`、`L_Wrist`、`R_Wrist` 不影响比较。

### 每支的 boundary

从 branch 根开始按层向下（BFS）寻找第一个在 Body 上存在同名骨的节点：

- branch 根已经同名时，它就是 boundary；
- BFS 检查整层，所以 branch 在找到同名骨前分叉时，会取这一层所有同名节点作为多个 boundary 根；
- 一整支都没有同名骨时，该分支失败；
- boundary 本身属于两边，同时进入隐藏子树和 mappable。

## 集合定义

对每侧的 boundary `b`：

```text
H_sub = union(Desc_Hands(b))
B_sub = union(Desc_Body(b))

Mappable       = H_sub ∩ B_sub          （按骨名）
BodyExclusive  = B_sub \ H_sub
HandsExclusive = HandsBranch \ B_sub
```

`Desc_*` 都包含 boundary 本身，并在各自模型的父骨树上计算。

### 所有权表

| 集合 | Hands 有效、非载具 | 载具 / Hands 无效 |
|---|---|---|
| Body 非手骨（`B \ B_sub`） | Body 可见 | Body 可见 |
| `BodyExclusive` | 随 Body 子树隐藏 | Body 可见 |
| `Mappable` | Hands 提供视觉，Body 对应骨隐藏 | Body 可见，Hands 清空 |
| `HandsExclusive` | Hands 提供视觉，Body 无对应骨 | 无对应 Body 骨 |

当映射有效且 Hands 是 active provider 时：

```text
HiddenOnBody = B_sub
```

否则：

```text
HiddenOnBody = ∅
```

因此 `BodyVisible = B \ B_sub` 在 `B_sub` 为完整子树闭包时保持与 Body 根相连。`Elbow` 这类 Body 独有辅助骨会随 Body 手臂子树一起隐藏，不会成为孤立可见点；它们也不会进入 mappable。

## 公共 API

方法挂在全局 `FirstPersonBody` 上。

### `IsHandBoneStatic(ent, bone)`：语义手区域

- 返回 `bone` 是否属于当前双模型映射的 `regionNames`。
- 包含 `Mappable`、`BodyExclusive` 以及 `HandsExclusive` 的名字；是“手区域分类”，**不是**可映射承诺。
- 不受 `IsFirstPersonActive`、载具、`Config.Enabled`、Body/Hands 实体当前是否存在影响。
- 依赖当前 LocalPlayer/Body 模型与已注册的 Hands 模型拓扑；Hands 模型第一次分析后，即使 `FpbHands` 在载具中被清空，缓存仍可用。
- `bone` 支持索引或骨名；无效输入返回 `false`。

### `IsHandBoneMappableStatic(ent, bone)`：静态可映射承诺

- 当且仅当骨名属于 `Mappable = H_sub ∩ B_sub` 时返回 `true`。
- 不随 active/载具状态变化。
- 外部按同名 remap 到 `FpbHands` 时应优先使用这个语义（active 场景用下面的 `IsHandBone`）。

### `IsHandBoneMappable(ent, bone)`：当前 active 可映射

同时满足以下条件才返回 `true`：

- 第一人称 active；
- 不在载具中；
- `FpbHands` 当前存在；
- 骨名属于 mappable 集合。

### `IsHandBone(ent, bone)`

保留的短名称，等价于 `IsHandBoneMappable`。它回答“当前是否应映射到 FpbHands”，不是 `IsHandBoneStatic` 的区域判断。PhysBlood 的 `mapHandHit` 继续使用它即可；需要记录静态区域时使用 `IsHandBoneStatic`。

### 示例

```lua
local p = LocalPlayer()

-- 当前是否应把命中 bone remap 到 FpbHands
local toHands = FirstPersonBody:IsHandBone(p, bone)

-- 静态手区域（可能包含 BodyExclusive）
local inRegion = FirstPersonBody:IsHandBoneStatic(p, bone)

-- 静态承诺可同名 remap 到 Hands
local mappable = FirstPersonBody:IsHandBoneMappableStatic(p, bone)
```

对 `df_hackclaw_arms.mdl`：

- `ValveBiped.Bip01_L_UpperArm`：区域 true，mappable true
- `ValveBiped.Bip01_L_Elbow`：区域 true，mappable false（Hands 模型没有同名骨，但作为 Body 子树一部分隐藏）
- `ValveBiped.Bip01_Spine4`：区域 false，mappable false

## 映射失败时的行为

任何分支识别、对称性校验、boundary 查找失败都会：

- 返回无效 mapping，并保留 `reason` 供调试；
- 不在 Body 上隐藏任何手骨（`HiddenOnBody = ∅`）；
- 清理 `FpbHands`，避免 Body/Hands 手臂同时显示造成重复；
- 所有 mappable 查询返回 `false`。

这是 fail-closed：宁可只显示原生 Body 手臂，也不凭猜测隐藏身体部位。

## 可见性事件

事件语义不变：

```lua
hook.Run("FirstPersonBody.HandBoneVisibilityChanged", player, change)
```

- `hidden = true`：Hands 成为 active provider，Body 隐藏 `B_sub`；`change.hands` 是新 Hands，`source = body`，`target = hands`。
- `hidden = false`：Body 手臂可见，Hands 被清空（进入载具、Hands 失效或无法建立映射）；`change.previousHands` 在 callback 内仍有效，callback 返回后 `Clear()`；`source = previousHands`，`target = body`。
- `FirstPersonBody.FirstPersonActiveChanged` 仍负责 active/死亡/观察者/第三人称/Config 关闭等生命周期。

## 缓存与调试

- 每个 `(Hands model, Body model)` 只构建一次 mapping。
- `FpbBody` 的可见性与同步索引都使用 `GetMapping.hiddenSet`；不再使用静态根骨表。
- 切换隐藏/显示时，先恢复上一次操作过的 scale，再按当前 hiddenSet 设置 NaN；`BuildBonePositions` 同步跳过 hiddenSet。
- `fpb_debug_hand_boundary` 打印 mapping：valid/reason、branch 数量与 size、topologyMatches、boundary 名称、hidden/region/mappable/差集名单。
- `fpb_debug_hand_bones` 仍用于打印 Hands 与 Player 的骨骼对照。

## 游戏内验证

正常第一人称、非载具，运行：

```text
fpb_debug_hand_boundary
```

预期（当前 `df_hackclaw_arms.mdl`）：

- `valid=true`
- 两个 branch，左右各 19 根有效命名骨
- `topologyMatches=true`
- boundary 为左右 `Clavicle`
- `mappable` 包含 Clavicle、UpperArm、Forearm、Hand、手指骨
- `bodyExclusive` 包含 Elbow、Bicep、Shoulder、Trapezius、Wrist、Ulna 等
- `handsExclusive` 为空（或仅有 Hands 模型独有骨）

API 对照：

```text
lua_run_cl local p=LocalPlayer(); for _,n in ipairs({"ValveBiped.Bip01_L_UpperArm","ValveBiped.Bip01_L_Elbow","ValveBiped.Bip01_Spine4"}) do print(n,"region",FirstPersonBody:IsHandBoneStatic(p,n),"mappableStatic",FirstPersonBody:IsHandBoneMappableStatic(p,n),"active",FirstPersonBody:IsHandBone(p,n)) end
```

正常第一人称预期：

```text
L_UpperArm  region true  mappableStatic true  active true
L_Elbow     region true  mappableStatic false active false
Spine4      region false mappableStatic false active false
```

进入载具后：

- `IsHandBoneStatic` / `IsHandBoneMappableStatic` 对区域/mappable 的返回值保持不变；
- `IsHandBone` / `IsHandBoneMappable` 返回 false；
- `fpb_debug_hand_boundary` 仍显示相同 mapping。

### 隐藏集合一致性

在正常第一人称、`FpbHands` 有效时，比较 Body 上的 NaN scale 与静态区域：

```text
lua_run_cl local p=LocalPlayer(); local b=FirstPersonBody:GetBody(); if not IsValid(b) then print("no body") return end; local function isnan(v) return v.x~=v.x or v.y~=v.y or v.z~=v.z end; local bad=0; for i=0,p:GetBoneCount()-1 do local region=FirstPersonBody:IsHandBoneStatic(p,i); local hidden=isnan(b:GetManipulateBoneScale(i) or Vector(1,1,1)); if region~=hidden then bad=bad+1; print("mismatch",i,p:GetBoneName(i),region,hidden) end end; print("region-vs-hidden mismatches",bad)
```

预期在 Body 上 `region-vs-hidden mismatches 0`。注意：`IsHandBone` 是 mappable 判断，BodyExclusive 不应拿它来验证隐藏集合。
