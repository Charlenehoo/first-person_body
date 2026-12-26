## 关键目录

- 本 MOD（First Person Body）工作区：`C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod\garrysmod\addons\first-person_body`
- GHM PhysBlood 联调 fork：`C:\Users\CharleneHoo\Dev\Gmod-Charlene\GHM-PhysBlood`
- 全部文档入口见 `docs/README.md`；引擎源码、API stub、兼容目标、movement 候选和全部其他参考路径统一见 `docs/references.md`。
- 本地 addon 同步工具：`C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod\garrysmod\addons\tools\sync_gmod_addons.py`。它只同步 Workshop `.gma`，不管理本项目的 Git 源码。

## 项目目标与硬约束

本项目是**个人自用的 Garry's Mod 第一人称体验垂直切片**，服务于本人的本地模组栈；不是通用 First Person Body 库或广泛第三方兼容层。修改前先读 `docs/project-positioning.md`。

- Body 与 Player 同模型、同位置、同姿势重合。不要为了相机避让整体移动 Body，或牺牲血液、贴花等世界空间效果的真实位置。
- 默认相机基点、瞄准补偿和可选平滑的细节见 `docs/first-person-implementation-decisions.md`。`camPos != shootPos` 是刻意设计；精确补偿是默认，正数 `fpb_aim_smoothing_tau` 只是显式 opt-in 的手感 tradeoff。不修改子弹 `Src`／`Dir` 来迁就相机。
- 每次 `CalcView` 只有一个最终返回 view，FPB 相机层是当前权威写者。自带相机写者的第三方模组必须关闭其相机，或把能力明确纳入 FPB 管线；`CalcViewModelView` 同理。
- 同一语义字段只有一个最终所有者。不要删除其它模组的全部 `CreateMove` 钩子，也不要把 raw view preprocessor 改造成全局责任链重放器。
- 移动与惯性是后续自研的可选模块：真实运动状态归移动控制器，相机反馈归 FPB 相机层，不复用外部移动模组的相机／视角权威。当前只实现了第一版身体体力资源与耗尽禁止冲刺门（见 `docs/movement-stamina.md`），惯性、其它移动限制和相机反馈尚未实现。
- 第三方兼容按实际使用的模组逐个讨论，不作为默认承诺。当前状态与未解决边界见 `docs/known-issues.md`。

## 提交规范

conventional: 如 `chore(AGENTS): 添加了提交规范`

## 测试规范

不做纯 lua 环境的 mock 测试，所有测试由用户在 GarrysMod runtime 中进行。

## LuaLS 检查

- 使用 VS Code 扩展 `sumneko.lua` 自带的 `lua-language-server.exe`（当前为 3.19.4）。可用 `code --locate-extension sumneko.lua` 定位扩展目录，可执行文件在 `server/bin/lua-language-server.exe`。
- 项目根目录的 `.luarc.json` 是唯一配置来源；其 `workspace.library` 指向当前 GMod API stub，`$schema` 指向仓库内的 `schema/LuaLS/vscode-lua/master/setting/schema.json`。不要用临时配置或用户级 VS Code 配置代替项目配置。
- 修改 Lua 代码后运行全项目诊断（PowerShell 示例）：

  ```powershell
  $ls = '<lua-language-server.exe 路径>'
  $out = Join-Path $env:TEMP 'fpb-luals.json'
  & $ls '--check=<仓库绝对路径>' --configpath=.luarc.json --checklevel=Hint --check_format=json --check_out_path=$out --logpath=(Join-Path $env:TEMP 'fpb-luals-log')
  ```

  随后读取 `$out`（按文件列出 diagnostics）。有问题时退出码为 1，0 条时为 0。

- 目标保持全项目 0 条诊断；若因故保留诊断，必须在答复中说明具体 `code` 和原因。
- 同时用 `luac -p` 检查修改过的 Lua 文件，并运行 `git diff --check`。
- 第三方 MOD 注入到 GMod 基础类型上的字段集中声明在仓库根目录的 `Type.lua`（`---@meta`），不要在业务文件里重复注入。
- LuaLS 不知道 `IsValid(nil)` 返回 `false`；对可能为 nil 的实体，用 `foo and foo:IsValid()` / `not foo or not foo:IsValid()` 的形式做 nil 收窄，而不是 `IsValid(foo)`。
- LuaLS 诊断不能替代 GarrysMod runtime 测试；运行时行为仍由用户在游戏中验证。

## 实验分支约定

后续实验性功能必须新开 Git 分支开发，不要直接在主分支上实验；验证通过并经用户确认后再合并回 `main`。
