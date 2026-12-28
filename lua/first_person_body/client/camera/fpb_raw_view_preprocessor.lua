-- Raw CUserCmd view-angle preprocessing.
--
-- This stage owns the vehicle raw yaw limit only. The first-person camera pitch
-- limit is applied to FpbAimCompensation's logical camera angles before its
-- trace, never to the final aim output written to cmd.
---@class FpbRawViewPreprocessor
local FpbRawViewPreprocessor = {}
FpbRawViewPreprocessor.__index = FpbRawViewPreprocessor

local FpbConfig = include("first_person_body/client/fpb_config.lua")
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

--- Applies the EC2-style vehicle yaw lock around the rendered-body center.
--- On foot the command is left untouched; camera pitch limiting belongs to
--- FpbAimCompensation and happens on its logical camera angles instead.
---@param cmd CUserCmd
---@param ply Player
function FpbRawViewPreprocessor:Process(cmd, ply)
    if not IsValid(ply) then return end

    if not ply:InVehicle() or not vehicleYawLockConVar:GetBool() then return end

    local rawAngles = cmd:GetViewAngles()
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
end

return FpbRawViewPreprocessor
