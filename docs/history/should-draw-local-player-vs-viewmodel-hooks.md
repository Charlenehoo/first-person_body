# 为什么 `ShouldDrawLocalPlayer` 返回 `true` 后不再触发 `PostDrawViewModel`

日期：2026-12-22

> **历史调研**：本文保留当时对 `ShouldDrawLocalPlayer` 与 viewmodel 绘制链的分析，仍是理解相关 hook 时序的背景资料；它不是当前实现规范。当前实现见 [current-implementation.md](../current-implementation.md)，文档入口见 [文档索引](../README.md)。

## 问题

本插件在 `ShouldDrawLocalPlayer` hook 中固定返回 `true` 后，`PostDrawViewModel`、`PreDrawViewModel` 等 viewmodel 相关 hook 都不再被调用。

```lua
hook.Add("ShouldDrawLocalPlayer", "FirstPersonBody.ShouldDrawLocalPlayer", function(ply)
    return true
end)
```

## 结论

**这不是 `PostDrawViewModel` 的调用顺序问题，而是本地玩家的 viewmodel 绘制阶段被整个跳过了。**

`ShouldDrawLocalPlayer()` 的语义不是“是否额外绘制玩家身体”，而是“本地玩家这次是否用**世界模型（第三人称方式）**表示，而不是使用 **viewmodel**”。

GMod 的 `ShouldDrawLocalPlayer` hook 返回 `true` 后：

1. 引擎把本地玩家判定为需要使用世界模型；
2. `CViewRender::ShouldDrawViewModel()` 返回 `false`，本地玩家的 viewmodel 不再进入绘制列表；
3. GMod 的 viewmodel hooks 绑定在“viewmodel 实际被绘制”的路径上，因此全部没有触发机会。

所以 `PostDrawViewModel` 不是被错误跳过，而是根本没有发生 viewmodel 绘制。

## 源码调用链

### 1. viewmodel 绘制入口直接检查 `ShouldDrawLocalPlayer()`

Source SDK 中 `CViewRender::ShouldDrawViewModel` 的判定如下（[viewrender.cpp](</C:/Users/CharleneHoo/Dev/Gmod-reference/source-sdk-2013/src/game/client/viewrender.cpp#L976-L994>)）：

```cpp
bool CViewRender::ShouldDrawViewModel( bool bDrawViewmodel )
{
    if ( !bDrawViewmodel )
        return false;

    if ( !r_drawviewmodel.GetBool() )
        return false;

    if ( C_BasePlayer::ShouldDrawLocalPlayer() )   // hook 返回 true 时命中这里
        return false;

    if ( !ShouldDrawEntities() )
        return false;

    if ( render->GetViewEntity() > gpGlobals->maxClients )
        return false;

    return true;
}
```

### 2. viewmodel 不进入渲染列表

`CViewRender::DrawViewModels` 根据上面的结果决定是否绘制玩家 viewmodel：

- 结果为 `false` 时，本地玩家的 viewmodel 不会进入 `DrawRenderablesInList`；
- 只有进入列表的渲染对象才会调用 `DrawModel()`。

对应代码位置：[viewrender.cpp](</C:/Users/CharleneHoo/Dev/Gmod-reference/source-sdk-2013/src/game/client/viewrender.cpp#L1051-L1151>)。

### 3. GMod 的 viewmodel hooks 依赖实际绘制

- `PreDrawViewModel` 在 viewmodel 即将绘制时触发；
- `PostDrawViewModel` 在 viewmodel 实际绘制完成后触发；
- 文档明确说明：`PreDrawViewModel` 返回 `true` 阻止默认渲染时，`PostDrawViewModel` **也不会被调用**，因为二者属于同一条绘制路径（[GM:PreDrawViewModel](https://wiki.facepunch.com/gmod/GM:PreDrawViewModel)、[GM:PostDrawViewModel](https://wiki.facepunch.com/gmod/GM:PostDrawViewModel)）。

`ShouldDrawLocalPlayer` 返回 `true` 时，这条路径从入口就被关闭，所以问题发生在 `PostDrawViewModel` 之前。

## 受影响的 hook

以下 hook 都依赖本次 viewmodel 绘制，因此都不会触发：

- `PreDrawViewModel`
- `PostDrawViewModel`
- `PostDrawPlayerHands`（在 base gamemode 的 `GM:PostDrawViewModel` 中调用，[cl_init.lua](</C:/Users/CharleneHoo/SteamLibrary/steamapps/common/GarrysMod/garrysmod/gamemodes/base/gamemode/cl_init.lua#L600-L627>)）
- `WEAPON:PreDrawViewModel`
- `WEAPON:PostDrawViewModel`
- `WEAPON:ViewModelDrawn`（在 `C_BaseViewModel::DrawModel()` 实际绘制后调用，[c_baseviewmodel.cpp](</C:/Users/CharleneHoo/Dev/Gmod-reference/source-sdk-2013/src/game/client/c_baseviewmodel.cpp#L351-L363>)）

注意：`PreDrawViewModel` 中返回 `false` 只是表示“不阻止绘制”，并不会强制引擎进入 viewmodel 绘制路径。

## 引擎切换到了世界模型路径

`ShouldDrawLocalPlayer()` 为 `true` 时，引擎还会把本地玩家的武器从 viewmodel 切换为世界模型：

- `C_BaseCombatWeapon::ShouldDrawUsingViewModel()` 返回 `false`（[c_basecombatweapon.cpp](</C:/Users/CharleneHoo/Dev/Gmod-reference/source-sdk-2013/src/game/client/c_basecombatweapon.cpp#L327-L330>)）
- `C_BaseCombatWeapon::ShouldDraw()` 改为返回 `true`，绘制自己的世界模型（[同文件](</C:/Users/CharleneHoo/Dev/Gmod-reference/source-sdk-2013/src/game/client/c_basecombatweapon.cpp#L434-L439>)）
- `C_BasePlayer::GetRenderedWeaponModel()` 选择 `GetActiveWeapon()` 而不是 `GetViewModel()`（[c_baseplayer.cpp](</C:/Users/CharleneHoo/Dev/Gmod-reference/source-sdk-2013/src/game/client/c_baseplayer.cpp#L1861-L1872>)）

所以实际发生的是：**玩家身体和武器改为世界模型绘制，viewmodel 绘制模式整体关闭**，而不是“身体多画了一份，同时 viewmodel 照画”。

## 对本插件的建议

### 推荐方案：使用 `CalcView` 的 `drawviewer`

First Person Body 需要的是“保留默认 viewmodel 流程，同时额外绘制本地玩家身体”，因此：

1. **不要注册返回 `true` 的 `ShouldDrawLocalPlayer` hook**；让它保持默认或返回 `nil`。
2. 在 `CalcView` 返回的 view 表中设置 `view.drawviewer = true`。

```lua
-- 在已有的 CalcView 返回表上设置
view.drawviewer = true

return view
```

`drawviewer` 会强制绘制本地玩家模型，但不会改变 viewmodel 使用的 `ShouldDrawLocalPlayer()` 判定，因此 `PreDrawViewModel`、`PostDrawViewModel`、`PostDrawPlayerHands` 仍会正常触发。

这也是 GMod wiki 在 `GM:ShouldDrawLocalPlayer` 页面给出的建议：如果在 `GM:CalcView` 中处理本地玩家绘制，优先考虑 `CamData.drawviewer`（[GM:ShouldDrawLocalPlayer](https://wiki.facepunch.com/gmod/GM:ShouldDrawLocalPlayer)、[CamData](https://wiki.facepunch.com/gmod/Structures/CamData)）。

如果之后还要单独处理第一人称武器视角，可以在 viewmodel hooks 恢复生效后，再使用 `render.RenderView`、`PreDrawViewModel`、`RenderScene` 等机制。现成的 Immersive First Person 插件也是使用 `CalcView` + `drawviewer = true` 的路线（[gmod-ifp](https://github.com/f0rever512/gmod-ifp)）。

### 如果必须保留 `ShouldDrawLocalPlayer = true`

那么就不能再依赖 viewmodel 类 hooks，只能在世界渲染路径中自行绘制，例如：

- `RenderScene`
- `PreDrawOpaqueRenderables`
- `PostDrawOpaqueRenderables`
- `PostDrawTranslucentRenderables`
- `PreDrawEffects` / `PostDrawEffects`

## 额外发现：`PreDrawViewModel` 返回 `false` 会覆盖默认实现

当前 addon 中有：

```lua
hook.Add("PreDrawViewModel", "FirstPersonBody.PreDrawViewModel", function(vm, ply, weapon, flags)
    return false
end)
```

GMod 的 `hook.Call` 规则是：**只要已注册 hook 返回非 `nil` 值，就直接使用该返回值，不再调用 gamemode 的默认函数**（[hook.lua](</C:/Users/CharleneHoo/SteamLibrary/steamapps/common/GarrysMod/garrysmod/lua/includes/modules/hook.lua#L123-L141>)）。

因此这个 `return false` 会阻断默认的 `GM:PreDrawViewModel`，导致 `WEAPON:PreDrawViewModel` 和玩家类的 `PreDrawViewModel` 都不会执行。

- 如果不需要干预，应该不返回值（返回 `nil`），或者移除该 hook；
- 这不是 `PostDrawViewModel` 不触发的原因，但会影响武器与玩家类自己的 PreDraw 逻辑。

同理，如果 `PostDrawViewModel` 返回 `true`，默认的 `GM:PostDrawViewModel` 也会被覆盖，玩家手部和 `WEAPON:PostDrawViewModel` 的默认处理会受影响。

## 排查时的验证方法

1. 暂时不注册 `ShouldDrawLocalPlayer`（或让它返回 `nil`）；
2. 确保 `r_drawviewmodel 1`、`r_drawentities 1`；
3. 观察 `PostDrawViewModel` 是否恢复打印；
4. 对比 `r_drawviewmodel 0`：它也会让 `ShouldDrawViewModel()` 返回 `false`，现象同样是 viewmodel hooks 全部不触发。

## 参考资料

- Source SDK `viewrender.cpp`：`CViewRender::ShouldDrawViewModel`、`CViewRender::DrawViewModels`
- Source SDK `c_baseplayer.cpp`：`C_BasePlayer::GetRenderedWeaponModel`、`C_BasePlayer::ShouldDrawLocalPlayer`
- Source SDK `c_basecombatweapon.cpp`：`ShouldDrawUsingViewModel`、`ShouldDraw`
- Source SDK `c_baseviewmodel.cpp`：`C_BaseViewModel::DrawModel`
- GMod base gamemode：`garrysmod/gamemodes/base/gamemode/cl_init.lua`
- GMod `garrysmod/lua/includes/modules/hook.lua`
- GMod API stub：`C:/Users/CharleneHoo/Dev/Gmod-reference/2026-11-22_19-12-58.lua/gm.lua`、`weapon.lua`、`structures.lua`
- GMod Wiki：`GM:ShouldDrawLocalPlayer`、`GM:PreDrawViewModel`、`GM:PostDrawViewModel`、`Structures/CamData`
