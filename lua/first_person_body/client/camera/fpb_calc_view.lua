-- Camera submodule: owns the custom CalcView behavior and knows nothing about Body.
---@class FpbCalcView
---@field private _eyeOrigin FpbCameraOrigin
---@field private _aimCompensation FpbAimCompensation
---@field private _viewState FpbViewState
local FpbCalcView = {}
FpbCalcView.__index = FpbCalcView

local cameraZnearConVar = GetConVar("fpb_camera_znear") or CreateClientConVar(
    "fpb_camera_znear",
    "0",
    true,
    false,
    "Override CalcView znear (0 keeps the incoming znear)",
    0,
    64
)

local cameraZfarConVar = GetConVar("fpb_camera_zfar") or CreateClientConVar(
    "fpb_camera_zfar",
    "0",
    true,
    false,
    "Override CalcView zfar (0 keeps the incoming zfar)",
    0,
    65536
)

---@param eyeOrigin FpbCameraOrigin
---@param aimCompensation FpbAimCompensation
---@param viewState FpbViewState
---@return FpbCalcView
function FpbCalcView.new(eyeOrigin, aimCompensation, viewState)
    return setmetatable({
        _eyeOrigin = eyeOrigin,
        _aimCompensation = aimCompensation,
        _viewState = viewState,
    }, FpbCalcView)
end

--- The camera origin is moved to the player's eyes attachment, then the
--- active gamemode's GM:CalcView is called with that origin. This keeps the
--- Facepunch base GM:CalcView chain (vehicle / drive / player class / weapon)
--- and any gamemode override intact without duplicating the base logic here.
---@param ply Player
---@param origin Vector
---@param angles Angle
---@param fov number
---@param znear number
---@param zfar number
---@return CamData|nil
function FpbCalcView:Calculate(ply, origin, angles, fov, znear, zfar)
    local gamemode = gmod.GetGamemode()
    if not gamemode then return nil end

    -- CreateMove may already have changed the engine view angles to the
    -- aim-corrected angles. Keep the camera on the independently tracked
    -- mouse angles so the crosshair direction does not feed back into itself.
    local cameraAngles = self._aimCompensation:GetCameraAngles(angles)

    -- This is the MVP camera shift: instead of parking the head behind the
    -- camera, move the camera to the eyes attachment (plus the configured
    -- forward offset along the camera angle).
    local eyeOrigin = self._eyeOrigin:Get(ply, cameraAngles)
    local viewOrigin = eyeOrigin or origin

    local cameraZnear = znear
    local znearOverride = cameraZnearConVar:GetFloat()
    if znearOverride > 0 then
        cameraZnear = znearOverride
    end

    local cameraZfar = zfar
    local zfarOverride = cameraZfarConVar:GetFloat()
    if zfarOverride > 0 then
        cameraZfar = zfarOverride
    end

    local view = gamemode:CalcView(ply, viewOrigin, cameraAngles, fov, cameraZnear, cameraZfar)
    if view and view.origin and view.angles then
        self._viewState:Set(view.origin, view.angles, view.fov)
    end

    return view
end

return FpbCalcView
