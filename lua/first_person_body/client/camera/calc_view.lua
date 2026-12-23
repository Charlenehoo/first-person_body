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

--- Mirrors the Facepunch base GM:CalcView chain, with the camera origin first
--- moved to the player's eyes attachment. The vehicle / drive / player class /
--- weapon view callbacks are still called in the same order as the base
--- gamemode.
---@param ply Player
---@param origin Vector
---@param angles Angle
---@param fov number
---@param znear number
---@param zfar number
---@return CamData|nil
function CalcView:Calculate(ply, origin, angles, fov, znear, zfar)
    ---@type CamData
    local view = {
        origin = origin,
        angles = angles,
        fov = fov,
        znear = znear,
        zfar = zfar,
        drawviewer = false,
    }

    -- This is the MVP camera shift: instead of parking the head behind the
    -- camera, move the camera to the eyes attachment.
    local eyeOrigin = self._eyeOrigin:Get(ply)
    if eyeOrigin then
        view.origin = eyeOrigin
    end

    local vehicle = ply:GetVehicle()
    if IsValid(vehicle) then
        return hook.Run("CalcVehicleView", vehicle, ply, view)
    end

    if drive.CalcView(ply, view) then
        return view
    end

    player_manager.RunClass(ply, "CalcView", view)

    local weapon = ply:GetActiveWeapon()
    if IsValid(weapon) then
        local func = weapon.CalcView
        if func then
            -- The copies keep the weapon callback from mutating our view table's
            -- backing objects before it returns.
            local newOrigin, newAngles, newFov = func(
                weapon,
                ply,
                Vector(view.origin),
                Angle(view.angles),
                view.fov
            )

            view.origin = newOrigin or view.origin
            view.angles = newAngles or view.angles
            view.fov = newFov or view.fov
        end
    end

    return view
end

return CalcView
