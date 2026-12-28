---@class FpbViewState
---@field private _origin Vector|nil
---@field private _angles Angle|nil
---@field private _fov number|nil
local FpbViewState = {}
FpbViewState.__index = FpbViewState

local FpbConfig = include("first_person_body/client/fpb_config.lua")
local auxViewCullDistanceConVar = FpbConfig.GetConVar("fpb_aux_view_cull_distance")
local AUXILIARY_VIEW_ANGLE_EPSILON = 0.01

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

--- Whether FPB's first-person visual duplicates should be skipped in the
--- current render context. FpbViewState holds the final main-view pose from
--- GM:CalcView; the global EyePos/EyeAngles describe the view currently being
--- rendered. A different pose marks an auxiliary view such as a mirror or an
--- RT camera, where the local Player's world model takes over.
---@param ply Player
---@return boolean
function FpbViewState:ShouldSkipFirstPersonVisual(ply)
    if ply and ply:IsValid() and ply:ShouldDrawLocalPlayer() then return true end

    local origin = self._origin
    local angles = self._angles
    if not origin or not angles then return false end

    local cullDistance = math.Clamp(
        auxViewCullDistanceConVar:GetFloat(),
        auxViewCullDistanceConVar:GetMin(),
        auxViewCullDistanceConVar:GetMax()
    )
    if EyePos():DistToSqr(origin) > cullDistance * cullDistance then return true end

    local sceneAngles = EyeAngles()
    return math.abs(math.AngleDifference(angles.p, sceneAngles.p)) > AUXILIARY_VIEW_ANGLE_EPSILON
        or math.abs(math.AngleDifference(angles.y, sceneAngles.y)) > AUXILIARY_VIEW_ANGLE_EPSILON
        or math.abs(math.AngleDifference(angles.r, sceneAngles.r)) > AUXILIARY_VIEW_ANGLE_EPSILON
end

return FpbViewState
