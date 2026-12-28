---@meta

-- 第三方 MOD 注入到基础类型上的字段，集中记录在这里供 LuaLS 使用。
-- 本文件不参与 GMod 运行时加载。

---@class Weapon
---@field ARC9 boolean|nil ARC9 Weapon Base 标记（SWEP.ARC9 = true）
---@field GetViewModelFOV (fun(self: Weapon): number|nil)|nil ARC9 Weapon Base 客户端注入的 ViewModel FOV 方法；非 ARC9 武器没有该字段
---@field DefaultHoldType string|nil 第三方武器 SWEP 的默认持枪姿态名
---@field ViewModelFOV number|nil GMod SWEP 基类的 viewmodel FOV 字段；API stub 未建模，Tool Gun 继承默认值 62

--- 客户端实体实例可设置的逐实体渲染回调；API stub 只声明了 ENTITY:RenderOverride。
---@class FpbBodyRenderEntity: Entity
---@field RenderOverride fun(self: FpbBodyRenderEntity, flags: number|nil): nil
