# 第一版移动资源：身体体力与冲刺门

日期：2026-12-26

状态：实验分支实现，等待运行时验收。

第一版只实现玩家资源，不实现移动惯性。资源是数值的，但行为输出只有两个状态：未耗尽时不改变任何移动；耗尽是锁存门，只禁止冲刺。

## 范围

- 只维护 **身体体力**，不维护手臂体力。
- 耗尽的唯一效果是从 `StartCommand` 的 `CUserCmd` 移除 `IN_SPEED`。
- 不改 `ForwardMove`、`SideMove`、速度、加速度、摩擦、跳跃、镜头、viewmodel、手部或血液。
- 没有体力 HUD、状态提示或 stamina 对视觉的反馈。

## 服务端权威

服务端每 0.1 秒运行一次资源更新：

1. 每个玩家的状态是 `value`、`exhausted`、`lastDrainTime`、`lastTickTime`。
2. 初始、出生和死亡后体力恢复到当前最大值，`exhausted = false`。
3. 只有实际在冲刺时才扣体力：存活、步行移动类型、在地面、不在载具、不蹲、非深水、按住 `IN_SPEED`，且水平速度超过当前 `GetWalkSpeed()` 的 1.05 倍。
4. 停止扣体力后，等待 `fpb_stamina_regen_delay` 秒，再按 `fpb_stamina_regen` 每秒恢复。
5. 体力降到耗尽阈值或以下时锁存 `exhausted = true`；只有恢复到解除阈值或以上才清除。锁存期间不扣体力，也不会因为恢复了一点就立即解除。
6. 客户端读到的是服务端同步的 `fpb_stamina`（数值）和 `fpb_stamina_exhausted`（锁存状态，规则为 NW2）。客户端不扣体力、不自行判断耗尽。

真实状态只在服务端写；播放器表上的 `Player.fpbStamina` 也是服务端私有状态。客户端和其他消费者通过 `FpbStamina.*` 或 NW2 值只读观察。

## 冲刺门

`FirstPersonBody.StaminaSprintGate` 注册在两个 realm 的 `StartCommand` 上：

- 服务端按权威锁存状态移除 `IN_SPEED`，阻止冲刺继续生效；
- 客户端根据同步过来的锁存状态也移除 `IN_SPEED`，使客户端预测与服务器保持一致；
- `fpb_disabled = 1` 或 `fpb_stamina_enabled = 0` 时门控不生效，服务端清空私有状态并把同步状态恢复为满体力／未耗尽。

锁存状态跨网络只在变化时写；数值只在差异达到 0.25 或处于耗尽状态时同步。门控是服务端权威的，所以在极端的单 tick 网络延迟下，客户端可能比服务器晚一个 tick 看到新的锁存状态。

## ConVar

这些是带 `FCVAR_REPLICATED | FCVAR_ARCHIVE` 的服务端 ConVar，定义在 `lua/first_person_body/shared/fpb_stamina_config.lua`。

| ConVar | 默认 | 说明 |
|---|---:|---|
| `fpb_stamina_enabled` | `1` | 启用身体体力与冲刺门 |
| `fpb_stamina_max` | `100` | 最大体力，范围 10–1000 |
| `fpb_stamina_drain` | `8` | 冲刺时每秒消耗，范围 0–100 |
| `fpb_stamina_regen` | `6` | 恢复时每秒恢复，范围 0–100 |
| `fpb_stamina_regen_delay` | `2` | 最后一次消耗后等待多少秒开始恢复，范围 0–30 |
| `fpb_stamina_exhaust_at` | `0` | 降到该值或以下锁存耗尽 |
| `fpb_stamina_resume_at` | `15` | 恢复到该值或以上解除耗尽 |

运行时会对阈值做合法夹紧：`exhaust_at` 不超过 `max - 0.1`，`resume_at` 至少为 `exhaust_at + 0.1` 且不超过 `max`，避免配置导致每个 tick 抖动。

## 只读 API

```lua
FpbStamina.IsEnabledFor(ply) -- 当前是否启用且未被 fpb_disabled 禁用
FpbStamina.Get(ply)          -- 服务端同步的当前身体体力
FpbStamina.IsExhausted(ply)  -- 当前同步的耗尽锁存；被禁用时返回 false
```

这些函数在客户端和服务端都可用；客户端读到的值以复制状态为准。`fpb_stamina` 是数值 `NW2Float`，`fpb_stamina_exhausted` 是状态 `NW2Bool`；业务代码不应把它们作为私有存储直接写。

## 明确尚未实现

- 速度／加速度／摩擦惯性；
- 禁止跳跃、禁止开火、禁止近战或禁用跳跃力度；
- 手臂体力、瞄准疲劳、瞄准抖动；
- 体力 HUD、音效、镜头或枪模反馈；
- 与 TarkovHealth／消耗品的联动；
- 玩家间差异、增益加成或体力消耗倍率。

后续移动模块应沿用这条所有权边界：移动控制器拥有真实运动状态和资源数值，FPB 相机层只读消费，不在相机层再写一份体力或速度。
