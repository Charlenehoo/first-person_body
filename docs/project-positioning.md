# 项目定位与架构边界

日期：2026-12-26

封版基线：`v0.3.0`（tag 指向 `b602b4a`，包含 FPB、ARC9／GHM PhysBlood／GCAL 联调和可选 aim smoothing）。

## 一句话定位

FPB 是**个人自用的 Garry's Mod 第一人称体验垂直切片**，服务于本人的本地模组栈。目标不是做通用 First Person Body 库，也不是做尽量广泛的第三方兼容层。

「First Person Body」是沿用下来的项目名和历史文件名。现在它代表一套协同设计的第一人称体验：可见身体与手部、相机与瞄准、武器／viewmodel 表现、血液等世界空间效果，以及后续自研的移动与手感。身体显示仍是基础，但不再是唯一的产品目标。

## 为什么调整定位

`v0.3.0` 之前，文档主要围绕「显示身体且保持 Player／Body 重合」展开，关注点是几何正确性、骨骼同步和血液锚点。对 ARC9、GHM PhysBlood、GCAL 做了运行时联调，定位了 Dynamic Landing 的相机写者冲突，并加入可选 aim smoothing 之后，项目真正提供的价值已经变成：

- 让第一人称身体、手部和血液在世界中保持一致；
- 让相机看到的准星与真实射击方向对齐；
- 让武器、viewmodel、FOV 和手部动画在同一帧、同一套相机语义下工作；
- 让第一人称运动、枪械反馈和视觉稳定性可以作为一个整体调校。

因此，项目从「First Person Body 的一个针对性实现」调整为「以 FPB 为基础的、个人导向的第一人称手感与表现工程」。精确的几何与状态约束仍然重要，但判断标准是它们是否服务于这套体验，而不是抽象通用性。

## 范围

### 在当前实现范围内

- 与 Player 同模型、同位置、同姿势的客户端 Body，以及独立的手部视觉提供者。
- 世界空间血液／伤口到可视实体和骨骼的稳定映射与生命周期事件。
- 相机原点与射击原点分离时的瞄准补偿。
- 相机原点、近远裁切、viewmodel FOV、翻转和绘制时序的协调。
- ARC9、GHM PhysBlood、GCAL 以及本机其它实际使用模组的针对性联调。
- 可显式选择的手感权衡，例如默认关闭的 aim angle 一阶平滑、调试用的共轴相机原点。

### 不在当前范围内

- 供任意 addon 无条件复用的通用 FPB 框架。
- 对任意相机、移动、动画或武器模组的全面兼容承诺。
- 接管或重写 GMod 的全局 hook 分派系统。
- 用外部移动模组替代本项目自己的第一人称运动设计。
- 为了「通用」而撤销 Player／Body 重合、真实射击原点或世界空间效果的基本语义。

## 架构决定

### 1. Body 与 Player 重合仍是底层约束

Body 不为了给相机让位而后移或偏移；相机的视觉问题在相机和表现层解决。否则血液、贴花等世界空间效果会脱离真实玩家位置。

### 2. `camPos != shootPos` 是允许的，并且是有意设计

射击原点保持 `ply:EyePos()`，不通过修改子弹 `Src`／`Dir` 来迁就相机。默认通过相机射线命中点解算 aim angles 并写入 cmd；`fpb_debug_native_camera_origin` 和 `fpb_eye_origin_forward_offset` 可用于比较原生基点或沿视线轴的共轴相机位置。

已验收的手感选项可以改变视觉与时间的权衡，但必须：

- 默认关闭，例如 `fpb_aim_smoothing_tau = 0`；
- 显式、可调，并在文档中说明代价；
- 不悄悄改变射击原点或改写子弹源。

### 3. `CalcView` 每次分派只有一个最终 view

FPB 的相机层是当前顶层 `CalcView` 的权威写者。其它模组如果也要返回自己的相机视图，就不是可以无视的旁观者；不能依赖不确定的钩子顺序自动叠加。第三方相机写入者应关闭，或把其能力明确纳入 FPB 的相机管线。

`CalcViewModelView` 同理，最终只有一个返回的 `(pos, ang)`。

### 4. 共享语义字段只有一个最终所有者

不是整个 `CreateMove` 只能有一个钩子，而是同一份语义只能有一个最终写者。当前分工是：

```text
cmd view angles / 鼠标观察输入 / 平滑后的 aim angles  → FPB
相机 pose / FOV / Body 与 Hands 的表现               → FPB
移动速度、加速度、摩擦、冲刺与移动状态                → 自研移动模块
武器自身的射击规则与弹药状态                           → 对应武器框架
```

其它代码可以读取这些状态，但不应偷偷写同一字段。不要通过删除所有第三方钩子来建立权威。

### 5. 移动模组由本项目自己设计

用户侧已验证 Dynamic Landing 的自定义相机与 FPB 冲突；外部移动模组通常也带有自己的镜头、lean 或相机惯性假设，无法对 `camPos != shootPos` 保持无知。后续的移动与惯性功能应当是：

- 本项目自己实现的可选模块；
- 实时运动状态由移动控制器拥有，适用于 GMod 的移动阶段和预测语义；
- 相机反馈由 FPB 相机层拥有，不在外部再注册一个顶层 `CalcView`；
- 可以与 FPB 同仓库、分模块开发，不必强行拆成独立可插拔 addon；
- 默认不启用，验证通过后再纳入主线。

`v0.3.0` 时还没有移动模块。当前实验分支已经加入第一版极简移动资源：只做服务端权威的**身体体力**和耗尽后禁止冲刺的二值门，不做惯性、速度缩放、镜头或枪模反馈。见 [movement-stamina.md](movement-stamina.md)。其余移动方向仍然后续逐项实现。

### 6. 第三方模组兼容是明确列出的适配，不是默认承诺

当前实际关心的联调对象是 ARC9、GHM PhysBlood、GCAL，以及本机的 Tarkov 系列和已知行为。每增加一个会写相机、视角、手部或 viewmodel 的模组，都应作为一个有边界的适配议题讨论。

## 名称与文档约定

- 项目名、目录 `first-person_body`、全局对象 `FirstPersonBody`、hook／事件前缀 `FirstPersonBody.*` 和内部类 `Fpb*` 暂时保留，不为了定位调整做大规模重命名。
- 本文是定位与架构边界的单一说明。
- [current-implementation.md](current-implementation.md) 记录当前实现行为；[naming-and-frame-timing.md](naming-and-frame-timing.md) 记录数据和时序约定；[known-issues.md](known-issues.md) 记录未解决或暂不支持的边界。
- [first-person-implementation-decisions.md](first-person-implementation-decisions.md) 记录第一人称实现取舍、对照表与瞄准补偿公式；[references.md](references.md) 集中列出本机参考路径和 movement 候选。
- `docs/phase-1-*` 等文档是历史阶段记录，不要求逐句符合当前定位。
- `v0.3.0` 是定位调整之前的封版基线；之后的文档和代码实验可以围绕本文调整，但不应把 tag 对应的行为说成已经改变。
