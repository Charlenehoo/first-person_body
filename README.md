# First Person Body（FPB）

FPB 是个人自用的 Garry's Mod 第一人称体验垂直切片，服务于我的本地模组栈。它协同设计第一人称身体与手部、相机与瞄准、武器/viewmodel 表现、世界空间效果，以及后续自研的移动与手感；目标不是通用 First Person Body 库或广泛第三方兼容层。

「First Person Body」是沿用下来的历史名称。当前代码封版基线为 `v0.3.0`，之后继续以文档和实验推进定位调整。

## 当前提供什么

- 与 Player 同模型、同位置、同姿势的客户端 Body，以及可被血液效果映射的 FpbHands。
- 相机原点与射击原点分离时的准星命中点瞄准补偿；默认精确，可选 aim angle 一阶平滑。
- Body／Hands 生命周期、手骨拓扑查询与可见性事件，供 GHM PhysBlood 等本机 addon 使用。
- 统一的世界／viewmodel FOV、ARC9 viewmodel 修正，以及 GCAL 手部动画的同帧刷新。
- 可选的服务端权威身体体力资源：耗尽时只禁止冲刺，不改变速度、惯性、镜头或枪模。
- 针对实际本地模组栈的诊断开关和已知边界记录。

## 当前边界

- 当前不是完整移动模组；自研移动与惯性仍是后续可选模块。
- Dynamic Landing 的翻滚动画可以使用，但其 custom camera system 与 FPB 争夺最终视角，当前需关闭。
- GCAL 活动轨道已适配；原版 VManip Base 暂不兼容。
- 第三方兼容按实际使用的模组逐个讨论，不作全面承诺。

## 常用开关

| ConVar | 默认 | 用途 |
|---|---:|---|
| `fpb_disabled` | `0` | `1` 时完全停止 FPB 功能并清理其实体／hooks |
| `fpb_eye_origin_forward_offset` | `0` | 从当前相机基点沿相机前向偏移，范围 -32–32 |
| `fpb_debug_native_camera_origin` | `0` | 设为 `1` 时改用 `ply:EyePos()` 基点，前向 offset 仍生效 |
| `fpb_aim_smoothing_tau` | `0` | 0 保持精确补偿；正数启用 aim angle 一阶平滑，范围 0–0.25 秒，会带来真实射击延迟 |
| `fpb_stamina_enabled` | `1` | 启用身体体力与耗尽禁止冲刺；详细参数见[身体体力文档](docs/movement-stamina.md) |

## 文档入口

完整文档地图、权威关系和阅读路径见 [docs/README.md](docs/README.md)。

- 项目为什么变成现在这样：[项目定位与架构边界](docs/project-positioning.md)
- 第一人称实现的具体取舍：[实现决策](docs/first-person-implementation-decisions.md)
- 当前代码到底怎样工作：[当前实现要点](docs/current-implementation.md)
- 供 GHM PhysBlood 等使用的公共接口：[对外 API](docs/public-api.md)
- 已知问题和暂不支持的边界：[known-issues.md](docs/known-issues.md)
- 第一版移动资源（身体体力与冲刺门）：[movement-stamina.md](docs/movement-stamina.md)
- 本机参考源码与 movement 候选：[references.md](docs/references.md)

## 开发约定

所有运行时测试由用户在 GarrysMod 中执行；修改 Lua 后按 [AGENTS.md](AGENTS.md) 运行 LuaLS、`luac -p` 和 `git diff --check`。实验功能使用独立分支，验收后再合并回 `main`。
