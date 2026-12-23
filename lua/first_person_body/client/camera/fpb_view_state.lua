---@class FpbViewState
---@field private _origin Vector|nil
---@field private _angles Angle|nil
---@field private _fov number|nil
local FpbViewState = {}
FpbViewState.__index = FpbViewState

---@return FpbViewState
function FpbViewState.new()
    return setmetatable({
        _origin = nil,
        _angles = nil,
        _fov = nil,
    }, FpbViewState)
end

--- Stores the final camera pose returned by GM:CalcView. This is the single
--- source of truth for code that needs the rendered camera pose.
---@param origin Vector
---@param angles Angle
---@param fov number|nil
function FpbViewState:Set(origin, angles, fov)
    self._origin = Vector(origin)
    self._angles = Angle(angles)
    self._fov = fov
end

---@return Vector|nil
function FpbViewState:GetOrigin()
    return self._origin and Vector(self._origin) or nil
end

---@return Angle|nil
function FpbViewState:GetAngles()
    return self._angles and Angle(self._angles) or nil
end

---@return number|nil
function FpbViewState:GetFov()
    return self._fov
end

return FpbViewState
