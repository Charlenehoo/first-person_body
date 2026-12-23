## 关键目录

Source 行为参考: `C:\Users\CharleneHoo\Dev\Gmod-reference\source-sdk-2013`
GarrysMod 行为参考: `C\Users\CharleneHoo\Dev\Gmod-reference\garrysmod`
GarrysMod API Stub: `C:\Users\CharleneHoo\Dev\Gmod-reference\2026-11-22_19-12-58.lua`, 注意, 虽然它以 `.lua` 结尾, 但是它是一个文件夹
GarrysMod 安装目录: `C:\Users\CharleneHoo\SteamLibrary\steamapps\common\GarrysMod`

## 提交规范

conventional: 如 `chore(AGENTS): 添加了提交规范`

## 测试规范

不做纯 lua 环境的 mock 测试, 所有测试由用户在 GarrysMod runtime 中进行

## 实验分支约定

后续实验性功能必须新开 Git 分支开发，不要直接在主分支上实验；验证通过并经用户确认后再合并回 `main`。
