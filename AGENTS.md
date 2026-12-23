## 关键目录

本 MOD（First Person Body）工作区: `C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod\garrysmod\addons\2-dev-first-person_body`
血液模组（GHM PhysBlood，联调目标）: `C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod\garrysmod\addons\steam-blood-GHM PhysBlood (GPU Fluid Blood Pools, Kubelka-Munk PBR & Spatter)-3824094759`
First Person Body 参考 MOD（Steam 3104967124，当前已禁用）: `C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod\garrysmod\addons\0-disabled\0-steam-framework-First Person Body-3104967124`
Full Body First Person 旧参考 MOD: `C:\Users\CharleneHoo\Dev\Gmod\Full Body First Person-246697182\916925021437666472_legacy.bin`
ARC9 Weapon Base 源码参考: `C:\Users\CharleneHoo\Dev\Gmod\ARC9 Weapon Base_2910505837`
Source 行为参考: `C:\Users\CharleneHoo\Dev\Gmod-reference\source-sdk-2013`
GarrysMod 行为参考: `C:\Users\CharleneHoo\Dev\Gmod-reference\garrysmod`
GarrysMod API Stub: `C:\Users\CharleneHoo\Dev\Gmod-reference\2026-11-22_19-12-58.lua`, 注意, 虽然它以 `.lua` 结尾, 但是它是一个文件夹
GarrysMod 安装目录: `C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod`

## 提交规范

conventional: 如 `chore(AGENTS): 添加了提交规范`

## 测试规范

不做纯 lua 环境的 mock 测试, 所有测试由用户在 GarrysMod runtime 中进行

## 实验分支约定

后续实验性功能必须新开 Git 分支开发，不要直接在主分支上实验；验证通过并经用户确认后再合并回 `main`。
