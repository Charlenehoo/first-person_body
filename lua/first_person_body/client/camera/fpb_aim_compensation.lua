---@class FpbAimCompensation
---@field private _cameraAngles Angle|nil
---@field private _lastAimAngles Angle|nil
---@field private _viewState FpbViewState
local FpbAimCompensation = {}
FpbAimCompensation.__index = FpbAimCompensation

local TRACE_DISTANCE = 100000
local MAX_PITCH_HARD_LIMIT = 89
local DEFAULT_MAX_PITCH_UP = 80
local DEFAULT_MAX_PITCH_DOWN = 70

local maxPitchUpConVar = GetConVar("fpb_max_pitch_up") or CreateClientConVar(
    "fpb_max_pitch_up",
    tostring(DEFAULT_MAX_PITCH_UP),
    true,
    false,
    "Maximum upward raw view pitch in degrees for First Person Body",
    0,
    MAX_PITCH_HARD_LIMIT
)

local maxPitchDownConVar = GetConVar("fpb_max_pitch_down") or CreateClientConVar(
    "fpb_max_pitch_down",
    tostring(DEFAULT_MAX_PITCH_DOWN),
    true,
    false,
    "Maximum downward raw view pitch in degrees for First Person Body",
    0,
    MAX_PITCH_HARD_LIMIT
)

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

---@return number
function FpbAimCompensation:GetMaxPitchUp()
    local value = maxPitchUpConVar and maxPitchUpConVar:GetFloat() or DEFAULT_MAX_PITCH_UP
    return math.Clamp(value, 0, MAX_PITCH_HARD_LIMIT)
end

---@return number
function FpbAimCompensation:GetMaxPitchDown()
    local value = maxPitchDownConVar and maxPitchDownConVar:GetFloat() or DEFAULT_MAX_PITCH_DOWN
    return math.Clamp(value, 0, MAX_PITCH_HARD_LIMIT)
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
    -- In Source/GMod angles negative pitch looks up and positive pitch looks down.
    local maxPitchUp = self:GetMaxPitchUp()
    local maxPitchDown = self:GetMaxPitchDown()
    local clampedRawAngles = Angle(
        math.Clamp(math.NormalizeAngle(rawAngles.p), -maxPitchUp, maxPitchDown),
        rawAngles.y,
        rawAngles.r
    )
    if not self._cameraAngles or not self._lastAimAngles then
        self._cameraAngles = Angle(clampedRawAngles)
        self._lastAimAngles = Angle(clampedRawAngles)
    end

    local cameraAngles = self._cameraAngles
    cameraAngles.y = cameraAngles.y
        + math.AngleDifference(clampedRawAngles.y, self._lastAimAngles.y)
    cameraAngles.p = math.Clamp(
        cameraAngles.p + math.AngleDifference(clampedRawAngles.p, self._lastAimAngles.p),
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
