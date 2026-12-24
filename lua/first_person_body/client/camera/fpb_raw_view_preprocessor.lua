-- Raw CUserCmd view-angle preprocessing.
--
-- This stage owns input-side constraints (raw pitch and vehicle yaw)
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

local vehicleYawLockConVar = GetConVar("fpb_vehicle_yawlock") or CreateClientConVar(
    "fpb_vehicle_yawlock",
    "1",
    true,
    false,
    "Restrict view yaw in vehicles to keep the first-person body from twisting into the camera",
    0,
    1
)

local vehicleYawLockMaxConVar = GetConVar("fpb_vehicle_yawlock_max") or CreateClientConVar(
    "fpb_vehicle_yawlock_max",
    "65",
    true,
    false,
    "Maximum vehicle view yaw in degrees away from the rendered body center",
    5,
    180
)

--- EC2 uses 0 for pod-style packs and 90 for seated/driving poses. The
--- clamped command yaw is expressed relative to that rendered-body center.
---@param ply Player
---@return number
local function GetVehicleYawCenter(ply)
    local sequenceName = ply:GetSequenceName(ply:GetSequence())
    if sequenceName == "drive_pd" then return 0 end

    local weapon = ply:GetActiveWeapon()
    if IsValid(weapon) and type(weapon.DefaultHoldType) == "string" then
        if string.lower(weapon.DefaultHoldType) == "pod" then return 0 end
    end

    return 90
end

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
--- this preserves the existing asymmetric pitch clamp. In vehicles it applies
--- the EC2-style yaw lock around the rendered-body center.
---@param cmd CUserCmd
---@param ply Player
function FpbRawViewPreprocessor:Process(cmd, ply)
    if not IsValid(ply) then return end

    local rawAngles = cmd:GetViewAngles()

    if ply:InVehicle() then
        if not vehicleYawLockConVar:GetBool() then return end

        local maxYaw = math.Clamp(vehicleYawLockMaxConVar:GetFloat(), 5, 180)
        local center = GetVehicleYawCenter(ply)
        local yaw = math.Clamp(
            math.NormalizeAngle(rawAngles.y - center),
            -maxYaw,
            maxYaw
        ) + center

        cmd:SetViewAngles(Angle(rawAngles.p, yaw, rawAngles.r))
        return
    end

    local pitch = math.Clamp(
        math.NormalizeAngle(rawAngles.p),
        -self:GetMaxPitchUp(),
        self:GetMaxPitchDown()
    )
    if pitch == rawAngles.p then return end

    cmd:SetViewAngles(Angle(pitch, rawAngles.y, rawAngles.r))
end

return FpbRawViewPreprocessor
