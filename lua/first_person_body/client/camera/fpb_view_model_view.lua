-- Camera submodule: owns CalcViewModelView behavior and knows nothing about Body.
---@class FpbViewModelView
---@field private _eyeOrigin FpbCameraOrigin
---@field private _viewState FpbViewState
local FpbViewModelView = {}
FpbViewModelView.__index = FpbViewModelView

---@param eyeOrigin FpbCameraOrigin
---@param viewState FpbViewState
---@return FpbViewModelView
function FpbViewModelView.new(eyeOrigin, viewState)
    return setmetatable({
        _eyeOrigin = eyeOrigin,
        _viewState = viewState,
    }, FpbViewModelView)
end

--- Applies the same eye-origin shift as CalcView, then calls the active
--- gamemode's GM:CalcViewModelView with the shifted positions. This keeps the
--- Facepunch base viewmodel chain (GetViewModelPosition / CalcViewModelView)
--- and any gamemode override intact without duplicating the base logic here.
---@param wep Weapon
---@param vm Entity
---@param oldEyePos Vector
---@param oldEyeAng Angle
---@param eyePos Vector
---@param eyeAng Angle
---@return Vector|nil
---@return Angle|nil
function FpbViewModelView:Calculate(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
    if not IsValid(wep) then return end

    local ply = LocalPlayer()
    local currentEyePos = eyePos
    local currentOldEyePos = oldEyePos

    if IsValid(ply) then
        -- Prefer the final CalcView pose so CalcView and CalcViewModelView
        -- consume the same origin. Fall back to FpbCameraOrigin before the first
        -- CalcView snapshot exists.
        local eyeOrigin = self._viewState:GetOrigin()
        if not eyeOrigin then
            eyeOrigin = self._eyeOrigin:Get(ply, eyeAng)
        end
        if eyeOrigin then
            -- Apply the same camera shift to the old eye position so weapon
            -- sway/lag calculations keep their original relative offset.
            local delta = eyeOrigin - eyePos
            currentEyePos = eyeOrigin
            currentOldEyePos = oldEyePos + delta
        end
    end

    local gamemode = gmod.GetGamemode()
    if not gamemode then return end

    return gamemode:CalcViewModelView(
        wep,
        vm,
        currentOldEyePos,
        oldEyeAng,
        currentEyePos,
        eyeAng
    )
end

return FpbViewModelView
