-- Camera submodule: owns CalcView behavior and knows nothing about Body.
---@class CalcView
---@field private _eyeOrigin EyeOrigin
local CalcView = {}
CalcView.__index = CalcView

---@param eyeOrigin EyeOrigin
---@return CalcView
function CalcView.new(eyeOrigin)
    return setmetatable({
        _eyeOrigin = eyeOrigin,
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
    -- This is the MVP camera shift: instead of parking the head behind the
    -- camera, move the camera to the eyes attachment.
    local eyeOrigin = self._eyeOrigin:Get(ply)
    local viewOrigin = eyeOrigin or origin

    local gamemode = gmod.GetGamemode()
    if not gamemode then return nil end

    return gamemode:CalcView(ply, viewOrigin, angles, fov, znear, zfar)
end

return CalcView
