# 文档索引

日期：2026-12-26

本文件是 FPB 文档的总入口。定位、实现、API、时序、历史记录和参考资料按职责分开；历史文档保留当时状态，不承担当前规范角色。

## 权威关系

1. **想做什么、为什么这样做**：先读 [project-positioning.md](project-positioning.md)，再看 [first-person-implementation-decisions.md](first-person-implementation-decisions.md)。
2. **当前行为是什么**：以当前代码、用户已验证的运行时行为和 [current-implementation.md](current-implementation.md)、[naming-and-frame-timing.md](naming-and-frame-timing.md) 为准。
3. **外部 addon 可以依赖什么**：[public-api.md](public-api.md) 与 [hand-bone-ssot.md](hand-bone-ssot.md)。
4. **历史文档**只解释演进过程和当时结论；如果与当前实现冲突，以当前定位、当前实现和代码为准。

## 先读这些

| 文档 | 回答的问题 | 状态 |
|---|---|---|
| [project-positioning.md](project-positioning.md) | FPB 现在是什么、范围到哪、哪些决策不可牺牲 | 当前规范 |
| [first-person-implementation-decisions.md](first-person-implementation-decisions.md) | Body／相机／射击原点为何这样取舍，aim 补偿和 smoothing 的代价 | 当前设计 |
| [current-implementation.md](current-implementation.md) | 当前 `main` 的模块、生命周期、相机、Body／Hands 和 ConVar | 当前行为 |
| [public-api.md](public-api.md) | 外部 addon 可用的对象、方法、事件、迁移约束 | 当前对外接口 |
| [movement-stamina.md](movement-stamina.md) | 第一版移动资源：身体体力、服务端权威、耗尽冲刺门和 ConVar | 实验实现 |

## 深入实现

| 文档 | 内容 |
|---|---|
| [naming-and-frame-timing.md](naming-and-frame-timing.md) | 命名约定、SSOT、CreateMove／CalcView／Hands 的每帧数据流和风险点 |
| [hand-bone-ssot.md](hand-bone-ssot.md) | 双模型手骨边界、mapping、隐藏集合与公共查询语义 |
| [pitfalls.md](pitfalls.md) | 已解决的踩坑过程与排查经验，不是当前规范 |

## 边界与问题

| 文档 | 内容 |
|---|---|
| [known-issues.md](known-issues.md) | 暂不兼容或尚未修复的问题，以及未来修复方向 |
| [references.md](references.md) | 官方源码、本机参考实现、联调目标、movement 候选路径与使用边界 |

## 历史归档

| 文档 | 历史内容 |
|---|---|
| [history/phase-1-body-and-pose.md](history/phase-1-body-and-pose.md) | Phase 1 创建 Body 与骨骼同步的起始设计、当时不做的内容和当时的模块结构 |
| [history/should-draw-local-player-vs-viewmodel-hooks.md](history/should-draw-local-player-vs-viewmodel-hooks.md) | 为什么 `ShouldDrawLocalPlayer` 为 true 后不会进入 viewmodel 绘制链；仍是理解 hook 时序的背景资料 |

## 实验与证据

| 文件 | 内容 |
|---|---|
| [experiments/2026-12-23-hand-bone-dump.md](experiments/2026-12-23-hand-bone-dump.md) | Hand 模型与 Player 模型骨骼对照分析；原始日志见 [evidence/2026-12-23-hand-bone-dump.txt](evidence/2026-12-23-hand-bone-dump.txt) |
| [evidence/2026-12-23-get-hands-comparison.txt](evidence/2026-12-23-get-hands-comparison.txt) | `GetHands` 与 hook hands 的对照原始日志 |
| [experiments/2026-12-24-camera-wall-bounds-probe.md](experiments/2026-12-24-camera-wall-bounds-probe.md) | 相机贴墙／穿墙的包围盒探针使用说明 |

## 按任务选择阅读路径

- **第一次接手项目**：project-positioning → current-implementation → first-person-implementation-decisions → docs/README（本文件）→ AGENTS.md。
- **修改相机、瞄准或 viewmodel**：project-positioning → first-person-implementation-decisions → naming-and-frame-timing → references（相关参考和已知冲突）→ known-issues。
- **给 GHM PhysBlood 或其他外部 addon 接线**：public-api → hand-bone-ssot → known-issues。
- **开始自研 movement**：project-positioning 的范围与架构决定 → first-person-implementation-decisions → references 的 movement 候选 → current-implementation 的钩子／时序入口。
- **排查历史行为**：pitfalls → history → experiments／evidence → known-issues。

## 维护规则

- 新增文档时同步更新本索引，并明确状态（当前规范／当前行为／参考资料／历史）。
- 代码行为变化时至少检查 current-implementation、naming-and-frame-timing、public-api 和 known-issues 是否需要更新。
- 历史文档不在原处改写成“最新结论”；需要更新就在当前文档说明，并保留历史原文和指向当前文档的链接。
- 定位或范围变化先改 project-positioning 和 AGENTS.md 的硬约束，再改各实现文档。
- 参考路径集中维护在 references.md，不把长路径清单重新塞回 AGENTS.md。
