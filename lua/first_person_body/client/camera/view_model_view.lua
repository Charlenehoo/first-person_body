-- Camera submodule: owns CalcViewModelView behavior and knows nothing about Body.
---@class ViewModelView
---@field private _eyeOrigin EyeOrigin
local ViewModelView = {}
ViewModelView.__index = ViewModelView

---@param eyeOrigin EyeOrigin
---@return ViewModelView
function ViewModelView.new(eyeOrigin)
    return setmetatable({
        _eyeOrigin = eyeOrigin,
    }, ViewModelView)
end

--- Mirrors the Facepunch base GM:CalcViewModelView chain while using the same
--- shifted eye origin as CalcView. Both weapon viewmodel callbacks are called.
---@param wep Weapon
---@param vm Entity
---@param oldEyePos Vector
---@param oldEyeAng Angle
---@param eyePos Vector
---@param eyeAng Angle
---@return Vector|nil
---@return Angle|nil
function ViewModelView:Calculate(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
    if not IsValid(wep) then return end

    local ply = LocalPlayer()
    local currentEyePos = eyePos
    local currentOldEyePos = oldEyePos

    if IsValid(ply) then
        local eyeOrigin = self._eyeOrigin:Get(ply)
        if eyeOrigin then
            -- Apply the same camera shift to the old eye position so weapon
            -- sway/lag calculations keep their original relative offset.
            local delta = eyeOrigin - eyePos
            currentEyePos = eyeOrigin
            currentOldEyePos = oldEyePos + delta
        end
    end

    local vmOrigin = Vector(currentEyePos)
    local vmAngles = Angle(eyeAng)

    local getViewModelPosition = wep.GetViewModelPosition
    if getViewModelPosition then
        local pos, ang = getViewModelPosition(
            wep,
            Vector(currentEyePos),
            Angle(eyeAng)
        )
        vmOrigin = pos or vmOrigin
        vmAngles = ang or vmAngles
    end

    local calcViewModelView = wep.CalcViewModelView
    if calcViewModelView then
        local pos, ang = calcViewModelView(
            wep,
            vm,
            Vector(currentOldEyePos),
            Angle(oldEyeAng),
            Vector(currentEyePos),
            Angle(eyeAng)
        )
        vmOrigin = pos or vmOrigin
        vmAngles = ang or vmAngles
    end

    return vmOrigin, vmAngles
end

return ViewModelView
