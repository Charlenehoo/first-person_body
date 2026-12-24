-- Raw CUserCmd view-angle preprocessing.
--
-- This stage owns input-side constraints (raw pitch and, later, vehicle yaw)
-- and writes only the processed raw angles back to the command. It must run
-- before FpbAimCompensation; aim compensation then consumes these raw angles
-- and computes the final eye-aim angles.
---@class FpbRawViewPreprocessor
local FpbRawViewPreprocessor = {}
FpbRawViewPreprocessor.__index = FpbRawViewPreprocessor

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

---@return FpbRawViewPreprocessor
function FpbRawViewPreprocessor.new()
    return setmetatable({}, FpbRawViewPreprocessor)
end

---@return number
function FpbRawViewPreprocessor:GetMaxPitchUp()
    local value = maxPitchUpConVar and maxPitchUpConVar:GetFloat() or DEFAULT_MAX_PITCH_UP
    return math.Clamp(value, 0, MAX_PITCH_HARD_LIMIT)
end

---@return number
function FpbRawViewPreprocessor:GetMaxPitchDown()
    local value = maxPitchDownConVar and maxPitchDownConVar:GetFloat() or DEFAULT_MAX_PITCH_DOWN
    return math.Clamp(value, 0, MAX_PITCH_HARD_LIMIT)
end

--- Applies input-side constraints to the raw command view angles. On foot,
--- this preserves the existing asymmetric pitch clamp. Vehicle-specific raw
--- constraints (for example a yaw lock) belong in this function as well.
---@param cmd CUserCmd
---@param ply Player
function FpbRawViewPreprocessor:Process(cmd, ply)
    if not IsValid(ply) or ply:InVehicle() then return end

    local rawAngles = cmd:GetViewAngles()
    local pitch = math.Clamp(
        math.NormalizeAngle(rawAngles.p),
        -self:GetMaxPitchUp(),
        self:GetMaxPitchDown()
    )
    if pitch == rawAngles.p then return end

    cmd:SetViewAngles(Angle(pitch, rawAngles.y, rawAngles.r))
end

return FpbRawViewPreprocessor
