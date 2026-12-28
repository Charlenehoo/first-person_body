---@class FpbAimCompensation
---@field private _cameraAngles Angle|nil
---@field private _lastAimAngles Angle|nil
---@field private _smoothedAimAngles Angle|nil
---@field private _viewState FpbViewState
local FpbAimCompensation = {}
FpbAimCompensation.__index = FpbAimCompensation

local FpbConfig = include("first_person_body/client/fpb_config.lua")
local aimSmoothingTauConVar = FpbConfig.GetConVar("fpb_aim_smoothing_tau")
local maxPitchUpConVar = FpbConfig.GetConVar("fpb_max_pitch_up")
local maxPitchDownConVar = FpbConfig.GetConVar("fpb_max_pitch_down")
local crouchMaxPitchUpConVar = FpbConfig.GetConVar("fpb_crouch_max_pitch_up")
local crouchMaxPitchDownConVar = FpbConfig.GetConVar("fpb_crouch_max_pitch_down")

local TRACE_DISTANCE = 100000

---@param viewState FpbViewState
---@return FpbAimCompensation
function FpbAimCompensation.new(viewState)
    return setmetatable({
        _cameraAngles = nil,
        _lastAimAngles = nil,
        _smoothedAimAngles = nil,
        _viewState = viewState,
    }, FpbAimCompensation)
end

function FpbAimCompensation:Reset()
    self._cameraAngles = nil
    self._lastAimAngles = nil
    self._smoothedAimAngles = nil
end

---@param fallback Angle
---@return Angle
function FpbAimCompensation:GetCameraAngles(fallback)
    return self._cameraAngles and Angle(self._cameraAngles) or fallback
end

---@return number
local function GetAimSmoothingTau()
    local tau = aimSmoothingTauConVar:GetFloat()
    if not (tau > 0) then return 0 end
    return math.min(tau, aimSmoothingTauConVar:GetMax())
end

---@return number
local function GetMaxPitchUp()
    return math.Clamp(maxPitchUpConVar:GetFloat(), maxPitchUpConVar:GetMin(), maxPitchUpConVar:GetMax())
end

---@return number
local function GetMaxPitchDown()
    return math.Clamp(maxPitchDownConVar:GetFloat(), maxPitchDownConVar:GetMin(), maxPitchDownConVar:GetMax())
end

---@return number
local function GetCrouchMaxPitchUp()
    return math.Clamp(
        crouchMaxPitchUpConVar:GetFloat(),
        crouchMaxPitchUpConVar:GetMin(),
        crouchMaxPitchUpConVar:GetMax()
    )
end

---@return number
local function GetCrouchMaxPitchDown()
    return math.Clamp(
        crouchMaxPitchDownConVar:GetFloat(),
        crouchMaxPitchDownConVar:GetMin(),
        crouchMaxPitchDownConVar:GetMax()
    )
end

--- Returns the current crouch blend from GMod's interpolated view offset.
--- The offset itself animates between standing and fully ducked, so applying
--- interpolated limits clamps an already-too-low view progressively instead of
--- snapping it on the key press. Falls back to the crouch flag if an addon has
--- flattened both view offsets to the same height.
---@param ply Player
---@return number
local function GetCrouchAmount(ply)
    local standingOffset = ply:GetViewOffset()
    local crouchedOffset = ply:GetViewOffsetDucked()
    local currentOffset = ply:GetCurrentViewOffset()
    local span = standingOffset.z - crouchedOffset.z
    if math.abs(span) < 0.0001 then
        return ply:Crouching() and 1 or 0
    end

    return math.Clamp((standingOffset.z - currentOffset.z) / span, 0, 1)
end

---@param ply Player
---@return number maxUp
---@return number maxDown
local function GetActivePitchLimits(ply)
    local crouchAmount = GetCrouchAmount(ply)
    local maxUp = Lerp(crouchAmount, GetMaxPitchUp(), GetCrouchMaxPitchUp())
    local maxDown = Lerp(crouchAmount, GetMaxPitchDown(), GetCrouchMaxPitchDown())
    return maxUp, maxDown
end

--- Optional first-order low-pass for the aim angles written to cmd. The
--- smoothed output is separate from cameraAngles so filtering never delays the
--- camera. The caller must store the returned angle as the next raw-delta
--- baseline; storing the unsmoothed target instead would leak the remaining
--- correction into the camera angles as fake mouse input.
---@param target Angle
---@return Angle
function FpbAimCompensation:_SmoothAimAngles(target)
    local tau = GetAimSmoothingTau()
    if tau <= 0 then
        self._smoothedAimAngles = nil
        return target
    end

    local smoothed = self._smoothedAimAngles
    if not smoothed then
        self._smoothedAimAngles = Angle(target)
        return Angle(target)
    end

    local deltaTime = math.Clamp(FrameTime(), 0, 0.1)
    local alpha = 1 - math.exp(-deltaTime / tau)
    local nextSmoothed = LerpAngle(alpha, smoothed, target)
    nextSmoothed.y = math.NormalizeAngle(nextSmoothed.y)
    self._smoothedAimAngles = nextSmoothed

    return Angle(nextSmoothed)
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
        self._smoothedAimAngles = nil
    end

    cameraAngles.y = cameraAngles.y
        + math.AngleDifference(rawAngles.y, lastAimAngles.y)
    -- Limit the logical camera pitch before the trace. Do not clamp the final
    -- aim angle: parallax compensation may legitimately put it outside this
    -- range. Clamping cmd instead would feed the clamp difference back into the
    -- next tick's raw-angle delta and pull the camera away from the boundary.
    -- Active limits blend with the animated crouch amount, so narrowing the
    -- range on a stance change moves the camera progressively instead of
    -- snapping it. Standing back up only widens the range; it never forces the
    -- view to return to a previous pitch.
    local maxPitchUp, maxPitchDown = GetActivePitchLimits(ply)
    cameraAngles.p = math.Clamp(
        cameraAngles.p + math.AngleDifference(rawAngles.p, lastAimAngles.p),
        -maxPitchUp,
        maxPitchDown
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

    local outputAimAngles = self:_SmoothAimAngles(aimAngles)
    cmd:SetViewAngles(outputAimAngles)
    self._lastAimAngles = Angle(outputAimAngles)
end

return FpbAimCompensation
