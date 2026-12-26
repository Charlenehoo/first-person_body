---@meta

-- 第三方 MOD 注入到基础类型上的字段，集中记录在这里供 LuaLS 使用。
-- 本文件不参与 GMod 运行时加载。

---@class Weapon
---@field ARC9 boolean|nil ARC9 Weapon Base 标记（SWEP.ARC9 = true）
---@field GetViewModelFOV (fun(self: Weapon): number|nil)|nil ARC9 Weapon Base 客户端注入的 ViewModel FOV 方法；非 ARC9 武器没有该字段
---@field DefaultHoldType string|nil 第三方武器 SWEP 的默认持枪姿态名
---@field ViewModelFOV number|nil GMod SWEP 基类的 viewmodel FOV 字段；API stub 未建模，Tool Gun 继承默认值 62

---@class FpbStaminaState
---@field value number Current server-side body stamina.
---@field exhausted boolean Latched exhausted state; cleared only at the resume threshold.
---@field lastDrainTime number CurTime of the last drain tick.
---@field lastTickTime number CurTime of the last server resource tick.

---@class Player
---@field fpbStamina FpbStaminaState|nil Server-only body-stamina state owned by the FPB stamina module.
