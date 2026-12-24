-- Raw CUserCmd view-angle preprocessing.
--
-- This stage owns input-side constraints (raw pitch and vehicle yaw)
-- and writes only the processed raw angles back to the command. It must run
-- before FpbAimCompensation; aim compensation then consumes these raw angles
-- and computes the final eye-aim angles.
---@class FpbRawViewPreprocessor
local FpbRawViewPreprocessor = {}
FpbRawViewPreprocessor.__index = FpbRawViewPreprocessor

local FpbConfig = include("first_person_body/client/fpb_config.lua")
local maxPitchUpConVar = FpbConfig.GetConVar("fpb_max_pitch_up")
local maxPitchDownConVar = FpbConfig.GetConVar("fpb_max_pitch_down")
local vehicleYawLockConVar = FpbConfig.GetConVar("fpb_vehicle_yawlock")
local vehicleYawLockMaxConVar = FpbConfig.GetConVar("fpb_vehicle_yawlock_max")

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
    return math.Clamp(maxPitchUpConVar:GetFloat(), maxPitchUpConVar:GetMin(), maxPitchUpConVar:GetMax())
end

---@return number
function FpbRawViewPreprocessor:GetMaxPitchDown()
    return math.Clamp(maxPitchDownConVar:GetFloat(), maxPitchDownConVar:GetMin(), maxPitchDownConVar:GetMax())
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

        local maxYaw = math.Clamp(
            vehicleYawLockMaxConVar:GetFloat(),
            vehicleYawLockMaxConVar:GetMin(),
            vehicleYawLockMaxConVar:GetMax()
        )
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
