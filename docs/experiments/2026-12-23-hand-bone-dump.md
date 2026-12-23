# Hand 骨骼调试日志分析

日期：2026-12-23

原始日志：[2026-12-23-hand-bone-dump.txt](../evidence/2026-12-23-hand-bone-dump.txt)

## 采样条件

- 控制台命令：`fpb_debug_hand_bones`
- 采样时机：下一次 `PostDrawPlayerHands`
- 武器：`weapon_physgun`
- hands 模型：`models/df_hackclaw/df_hackclaw_arms.mdl`
- hands 骨骼数：43
- 采样前对 hands 与 player 都调用了 `SetupBones()`

## 关键观察

### 1. hands 使用的是另一个模型

hands 模型是 `models/df_hackclaw/df_hackclaw_arms.mdl`，只有 43 根骨骼；
玩家模型至少包含 59 根骨骼（日志中玩家骨骼 id 最大为 58）。

因此不能复用 Body 那套“同模型、同索引骨骼直接同步”的假设。

### 2. 同名骨骼的索引不同

日志中 39 根有效 hand 骨骼都能在玩家身上按名字找到同名骨骼，但索引并不一致：

| 骨骼 | hand id | player id | 位置距离 (u) |
|---|---:|---:|---:|
| `ValveBiped.Bip01_Spine4` | 0 | 12 | 12.9 |
| `ValveBiped.Bip01_L_Clavicle` | 1 | 38 | 9.9 |
| `ValveBiped.Bip01_L_UpperArm` | 2 | 39 | 13.0 |
| `ValveBiped.Bip01_L_Forearm` | 3 | 40 | 30.4 |
| `ValveBiped.Bip01_L_Hand` | 4 | 43 | 35.2 |
| `ValveBiped.Bip01_R_Clavicle` | 20 | 13 | 12.7 |
| `ValveBiped.Bip01_R_UpperArm` | 21 | 14 | 17.1 |
| `ValveBiped.Bip01_R_Forearm` | 22 | 15 | 22.6 |
| `ValveBiped.Bip01_R_Hand` | 23 | 18 | 28.4 |

上表只列了位置明显有效、未折叠的 9 根手臂/躯干骨骼。

### 3. 位置接近，但不重合

这 9 根同名手臂/躯干骨骼的世界位置距离为 **9.9 到 35.2 单位**，且差值方向和长度不一致。
这说明不是简单的固定平移；两个模型的骨骼长度、绑定姿势和动画姿态都不同。

### 4. 角度也不一致

即使名称相同，角度也不能直接比较。例如：

- `L_Hand`
  - hand：`p=-8.391, y=7.049, r=79.055`
  - player：`p=6.894, y=-7.741, r=76.406`
- `R_UpperArm`
  - hand：`p=0.000, y=-90.001, r=179.999`
  - player：`p=60.704, y=-138.348, r=119.762`

hand 模型的右臂多根骨骼角度固定在 `y=-90` 附近，说明其有自己的模型绑定方向和固定姿势。
同名骨骼只代表“语义上是同一部位的骨骼”，不代表它们的局部坐标轴或世界变换相同。

### 5. 大量骨骼处于折叠/停放位置

- hand 有 20 根骨骼落在同一个点
  `(461.128, 565.183, -12315.375)`，角度接近零；
  其中 4 根是 `__INVALIDBONE__`（id 39-42）。
- player 的 30 根手指骨全部落在同一个点
  `(448.000, 576.000, -12287.080)`，角度全为零。

这些位置显然不是正常的活动骨骼位置。后续做骨骼匹配、附着效果或距离比较时，
必须过滤这种折叠/停放状态的骨骼，否则会得到大量假阳性或巨大的位置差。

player 的手指骨被统一停放到固定点，不是本插件 Body 逻辑修改的结果
（本插件只把 player 骨骼复制到 Body，不修改 player 本身）；需要确认是否有其他插件在
park 玩家手指骨。

## 结论

1. **hand 的 3D 位置是可以知道的**：日志是在实际 `PostDrawPlayerHands` 时读取的
   world-space 骨骼位置与角度，说明 viewmodel 的 3D 信息没有丢失。
2. **“viewmodel/hand 与玩家骨骼对齐”只做到接近，不是重合**：
   - 同名骨骼索引不同；
   - 位置差约 10-35u；
   - 旋转轴/角度差异很大；
   - 大量骨骼处于折叠/停放位置。
3. **不能把 Body 的同索引直接同步方式套到 hands 上**。
   hands 是另一个模型，至少要按骨骼名映射。
4. **也不能把同名 player 骨骼矩阵直接复制给 hands 或反过来**：
   两个模型的绑定姿势和骨骼轴向不同，需要额外确定 retarget/offset 规则。
5. 后续如需在 hand 上附着 3D 效果，优先使用 hands 自己的骨骼矩阵；
   如果要把 hand 与玩家/身体做关联，必须先明确是对齐世界位置、方向还是只做视觉近似，
   并显式处理折叠骨骼和 `__INVALIDBONE__`。
