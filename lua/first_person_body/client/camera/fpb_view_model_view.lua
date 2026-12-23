-- Camera submodule: owns CalcViewModelView behavior and knows nothing about Body.
---@class FpbViewModelView
---@field private _eyeOrigin FpbCameraOrigin
---@field private _viewState FpbViewState
local FpbViewModelView = {}
FpbViewModelView.__index = FpbViewModelView

local debugViewmodelStateConVar = GetConVar("fpb_debug_viewmodel_state") or CreateClientConVar(
    "fpb_debug_viewmodel_state",
    "0",
    false,
    false,
    "Debug: log main/viewmodel FOV and eye input state",
    0,
    1
)

local lastDebugPrint = 0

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

    if debugViewmodelStateConVar:GetBool() and CurTime() >= lastDebugPrint + 1 then
        lastDebugPrint = CurTime()

        local stateOrigin = self._viewState:GetOrigin()
        local stateAngles = self._viewState:GetAngles()
        local stateFov = self._viewState:GetFov()
        local ownerFov = -1
        if IsValid(ply) and ply.GetFOV then
            ownerFov = ply:GetFOV()
        end
        local weaponFov = -1
        if wep.GetViewModelFOV then
            local ok, value = pcall(wep.GetViewModelFOV, wep)
            if ok and value then
                weaponFov = value
            end
        end

        local positionDelta = stateOrigin and (stateOrigin - eyePos):Length() or -1
        local pitchDelta = stateAngles and math.AngleDifference(stateAngles.p, eyeAng.p) or 0
        local yawDelta = stateAngles and math.AngleDifference(stateAngles.y, eyeAng.y) or 0
        local rollDelta = stateAngles and math.AngleDifference(stateAngles.r, eyeAng.r) or 0

        print(string.format(
            "[FPB debug] fov_desired=%s viewmodel_fov=%s ownerFOV=%s weaponFOV=%s stateFOV=%s positionDelta=%.3f angleDelta=(%.3f, %.3f, %.3f)",
            GetConVar("fov_desired"):GetString(),
            GetConVar("viewmodel_fov"):GetString(),
            tostring(ownerFov),
            tostring(weaponFov),
            tostring(stateFov),
            positionDelta,
            pitchDelta,
            yawDelta,
            rollDelta
        ))
    end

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
