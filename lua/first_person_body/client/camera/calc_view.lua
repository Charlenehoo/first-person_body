-- Camera submodule: owns CalcView behavior and knows nothing about Body.
---@class CalcView
---@field private _eyeOrigin EyeOrigin
---@field private _aimCompensation AimCompensation
local CalcView = {}
CalcView.__index = CalcView

---@param eyeOrigin EyeOrigin
---@param aimCompensation AimCompensation
---@return CalcView
function CalcView.new(eyeOrigin, aimCompensation)
    return setmetatable({
        _eyeOrigin = eyeOrigin,
        _aimCompensation = aimCompensation,
    }, CalcView)
end

--- The camera origin is moved to the player's eyes attachment, then the
--- active gamemode's GM:CalcView is called with that origin. This keeps the
--- Facepunch base CalcView chain (vehicle / drive / player class / weapon)
--- and any gamemode override intact without duplicating the base logic here.
---@param ply Player
---@param origin Vector
---@param angles Angle
---@param fov number
---@param znear number
---@param zfar number
---@return CamData|nil
function CalcView:Calculate(ply, origin, angles, fov, znear, zfar)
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

    return gamemode:CalcView(ply, viewOrigin, cameraAngles, fov, znear, zfar)
end

return CalcView
