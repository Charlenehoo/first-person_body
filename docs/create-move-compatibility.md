# CreateMove 输入与 hook 顺序兼容性

日期：2026-12-28

## 1. 背景

GMod 的 `hook.Add("CreateMove", ...)` 使用普通 Lua 表注册，`hook.Call` 通过 `pairs`
遍历，没有优先级，也不保证插件之间的执行顺序。当前命令的 `cmd:GetViewAngles()` 可能已经
包含：

- 引擎处理后的鼠标输入；
- 键盘转向和手柄输入；
- 更早执行的其他 `CreateMove` 回调写入的角度；
- 上一帧某个插件写回的最终角度。

`FpbAimCompensation` 用“当前 `cmd:GetViewAngles()` − 上一帧 `_lastAimAngles`”得到视角增量，
再更新 `_cameraAngles`。因此其他插件通过 `cmd:SetViewAngles` 写入的角度会被当成输入进入
相机状态。Tarkov Movement 的 `TarkovMovement_ArmShake` 和 Tarkov Health 的
`TarkovHealth_Tremor` 都会在 `CreateMove` 中写入增量式视角抖动。

## 2. 当前结论：保留命令视角差分输入

力竭抖动的需求是“枪口指向有变化”，不要求与原始抖动逐帧精确一致。实测与推导表明，保留当前
`cmd:GetViewAngles()` 差分输入时，两种执行顺序都能保留抖动：

### Tarkov 的 ArmShake 先执行，FPB 后执行

```text
Tarkov：cmd 角度 += Δoff_n
FPB：把 Δoff_n 并入 _cameraAngles，并重新计算 aim
```

Tarkov 写入 `cmd` 的角度会被 FPB 覆盖，但 `Δoff_n` 已经进入 `_cameraAngles`，所以相机会抖，
补偿后的 aim 也会跟着抖。

### FPB 先执行，Tarkov 后执行

```text
FPB：先写入 Aim_n
Tarkov：在 Aim_n 上追加 Δoff_n
下一帧 FPB：读到这个 Δoff_n，将其并入 _cameraAngles
```

Tarkov 的写入直接保留在当前帧最终 `cmd` 中，下一帧又被 FPB 吸收进相机角。因此同样有抖动。

因为 Tarkov 写入的是逐帧差分，累计效果是 `Σ Δoff = off_n - off_0`。抖动结束后 `off` 回到
0，相机也回到原来的角度；它只会在相机和 aim 上叠加一段有界抖动，不会产生永久偏移。差异只是
相机与最终 aim 之间可能有一帧左右的相位差，对于“需要抖动”这一目标可以接受。

补充注意：

- 默认 `fpb_aim_smoothing_tau = 0.1` 只平滑最终 aim，因此枪口抖动的幅度会被衰减，但相机抖动
  仍在。若希望枪口更贴近 Tarkov 的原始抖动，可把 `tau` 设为 0 对比。
- 相机 pitch 接近 `fpb_max_pitch_up`／`fpb_max_pitch_down`（或蹲下对应限位）时，抖动可能被
  限位部分夹取。

因此当前不新增输入模式 ConVar，也不改变原有输入路径。

## 3. 尝试过但已回滚：直接使用 `cmd:GetMouseX/Y`

实验分支 `exp/aim-input-cmd-mouse` 曾实现 `fpb_aim_input_mode`（默认使用 `GetMouseX/Y`）：

```lua
pitchDelta = cmd:GetMouseY() * m_pitch
yawDelta   = -cmd:GetMouseX() * m_yaw
```

运行时结果是：

- 旧路径（`cmd:GetViewAngles()` 差分）有力竭时的枪口指向抖动；
- 鼠标增量路径没有抖动。

原因是当前实际 hook 顺序中 `TarkovMovement_ArmShake` 先于 FPB 执行；FPB 改用干净的鼠标输入后
重新写入最终 aim，覆盖了 Tarkov 的写入。它虽然消除了相机状态被其他插件角度写入污染的问题，
却同时丢掉了 Tarkov 的意图效果。

该方案的其他限制：

- 只覆盖鼠标视角，键盘转向和手柄／摇杆视角不会进入相机；
- GMod 在低 tickrate 下存在 `GetMouseX/Y` 偶发为 0 的报告
  （[garrysmod-issues#4796](https://github.com/Facepunch/garrysmod-issues/issues/4796)）；
- 其他插件仍可通过 `InputMouseApply` 中的 `SetMouseX/SetMouseY` 改写鼠标增量，例如
  Tarkov Movement 的 FreeLook 会清零它们；
- 它只解决输入来源，不解决“最终 `cmd` 角度由谁写入”的问题。

基于上述结果，实验代码和 `fpb_aim_input_mode` 已回滚，仅保留本文档记录。

## 4. 备选方案：接管 `CreateMove` hook 注册并回放

状态：**未实施**。只有将来确实需要“相机输入与最终 cmd 写入者同时隔离”时再考虑。

思路是保存 `local originalHookAdd = hook.Add`，只在 `eventName == "CreateMove"` 时把回调
收进自己的注册表，不再注册到 GMod 的 `CreateMove` 总线；其他事件直接转发。然后用
`originalHookAdd` 注册唯一一个真正的 `CreateMove` dispatcher，由它按固定顺序运行 FPB 与保存
的回调。

如果同时采用鼠标输入模式，顺序目标应是：

```text
FPB 先计算并写入 Aim
→ 再回放其他插件的 CreateMove 回调
```

这样 Tarkov 的角度增量会在 FPB 之后写入最终 `cmd`，而 FPB 的相机输入不受污染。若反过来让其他
插件先执行、FPB 最后执行，鼠标输入模式仍会覆盖 Tarkov 的最终角度写入，无法保留抖动。

必须处理的问题：

1. **接管前已有的 hook**：枚举 `hook.GetTable().CreateMove`，用 `originalHookRemove` 移除并
   转入注册表。接管前的回调没有可靠注册顺序，只能保存接管时观察到的顺序。
2. **运行期移除**：必须同时接管 `hook.Remove("CreateMove", ...)`，否则其他插件移除自己的
   hook 后，影子注册表仍会回放它。
3. **`hook.GetTable()` 可见性**：被接管的回调不会出现在 GMod 的
   `hook.GetTable().CreateMove` 中。GCAL 对其他事件存在通过 `hook.GetTable()` 直接读取回调
   并调用的做法，因此隐藏回调存在破坏第三方代码的风险。
4. **返回值语义**：GMod 的 `hook.Call` 在任一 hook 返回非 `nil` 时停止后续 hook，并跳过
   `GM:CreateMove`。dispatcher 必须保存并传播该返回值。
5. **`GM:CreateMove`**：GMod 在所有 `CreateMove` hooks 之后仍会调用 `GM:CreateMove`。接管
   hooks 不能阻止 gamemode 再写角度；若要保证 FPB 是最终写入者，还需要包装
   `GM:CreateMove` 或在设计上明确不处理 gamemode。
6. **动态增删与重载**：需要持续捕获后续新增、重新添加、替换的回调，并避免与已经包装过
   `hook.Add` 的第三方库冲突。
7. **重入**：其他代码若在回调内部手工调用 `hook.Run("CreateMove", ...)`，dispatcher 需要
   防止重入或按明确语义处理。

当前已安装插件中没有发现直接读取 `GetTable().CreateMove` 或手工 `hook.Run("CreateMove")`
的代码，但这只说明当前环境风险较低，不代表第三方生态中不存在。

## 5. 其他相关点

- GMod 的 `CalcView` 也没有 hook 顺序保证。Tarkov Movement 的 LeanRoll／FreeLook 是在
  `CalcView` 中原地修改 `angles`；FPB 的 `CalcView` 已有自己的 `_cameraAngles` 并返回完整
  view，因此这类修改可能不会进入 FPB 相机。该问题不属于本次回滚范围。
- `lua/autorun/hooks_util.lua` 当前仍含一个会自动移除 `ARC9.CalcView` 的演示调用。该文件在
  正式实施任何 hook 接管方案前必须先清理，不能带着演示直接投入生产。
