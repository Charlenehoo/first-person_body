---@class FpbAimCompensation
---@field private _cameraAngles Angle|nil
---@field private _lastAimAngles Angle|nil
---@field private _viewState FpbViewState
local FpbAimCompensation = {}
FpbAimCompensation.__index = FpbAimCompensation

local TRACE_DISTANCE = 100000

---@param viewState FpbViewState
---@return FpbAimCompensation
function FpbAimCompensation.new(viewState)
    return setmetatable({
        _cameraAngles = nil,
        _lastAimAngles = nil,
        _viewState = viewState,
    }, FpbAimCompensation)
end

function FpbAimCompensation:Reset()
    self._cameraAngles = nil
    self._lastAimAngles = nil
end

---@param fallback Angle
---@return Angle
function FpbAimCompensation:GetCameraAngles(fallback)
    return self._cameraAngles and Angle(self._cameraAngles) or fallback
end

--- Adapted from Enhanced ThirdPerson's ThirdpersonEnhanced_CreateMove:
--- trace from the shifted camera origin along the camera angles, then aim the
--- player's actual eye at that hit point so shots hit what the crosshair sees.
---@param cmd CUserCmd
function FpbAimCompensation:OnCreateMove(cmd)
    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() or ply:InVehicle() then
        self:Reset()
        return
    end

    local rawAngles = cmd:GetViewAngles()
    local cameraAngles = self._cameraAngles
    local lastAimAngles = self._lastAimAngles
    if not cameraAngles or not lastAimAngles then
        cameraAngles = Angle(rawAngles)
        lastAimAngles = Angle(rawAngles)
        self._cameraAngles = cameraAngles
        self._lastAimAngles = lastAimAngles
    end

    cameraAngles.y = cameraAngles.y
        + math.AngleDifference(rawAngles.y, lastAimAngles.y)
    cameraAngles.p = math.Clamp(
        cameraAngles.p + math.AngleDifference(rawAngles.p, lastAimAngles.p),
        -89,
        89
    )

    local cameraOrigin = self._viewState:GetOrigin() or EyePos()
    local viewAngles = self._viewState:GetAngles() or cameraAngles
    local tr = util.TraceLine({
        start = cameraOrigin,
        endpos = cameraOrigin + viewAngles:Forward() * TRACE_DISTANCE,
        filter = ply,
    })

    local aimAngles = (tr.HitPos - ply:EyePos()):Angle()
    aimAngles = Angle(aimAngles.p, aimAngles.y, 0)

    cmd:SetViewAngles(aimAngles)
    self._lastAimAngles = Angle(aimAngles)
end

return FpbAimCompensation
